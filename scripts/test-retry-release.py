"""Offline fixtures for the Release retry policy and its GitHub REST calls."""

from contextlib import redirect_stdout
from copy import deepcopy
import importlib.util
from io import StringIO
import os
from pathlib import Path
import sys
import unittest
from unittest.mock import patch


module_path = Path(__file__).with_name("retry-release.py")
module_spec = importlib.util.spec_from_file_location("retry_release", module_path)
retry = importlib.util.module_from_spec(module_spec)
sys.modules[module_spec.name] = retry
module_spec.loader.exec_module(retry)

RUN_ID = 52068361376
WORKFLOW_ID = 337749740
RELEASE_SHA = "f221eb7ddb7ea12273cc423292f98a2aab67e3c8"
DEFAULT_SHA = "af223d0fc734e74c1104af696de912e1141d0dc2"
TAG_OBJECT = "a" * 40
RUN_PATH = f"actions/runs/{RUN_ID}"
PAGES = "?per_page=100&page=1"
QUEUE_FAILURE = {"annotation_level": "failure", "message": retry.UNASSIGNED_RUNNER}
QUEUE_NOTICE = {
    "annotation_level": "notice",
    "message": "Due to capacity constraints, jobs targeting macOS arm64 runners may experience longer queue times.",
}
DISCONNECTED_RUNNER = {
    "annotation_level": "failure",
    "message": (
        "The hosted runner lost communication with the server. Anything in your workflow that terminates "
        "the runner process, starves it for CPU/Memory, or blocks its network access can cause this error."
    ),
}


def job(job_id, name, conclusion, *, runner_id=0, steps=()):
    return {
        "id": job_id,
        "name": name,
        "status": "completed",
        "conclusion": conclusion,
        "steps": [{"name": step_name, "conclusion": result} for step_name, result in steps],
        "runner_id": runner_id,
        "runner_name": "GitHub Actions 42" if runner_id else "",
        "check_run_url": f"https://api.github.com/repos/{retry.REPOSITORY}/check-runs/{job_id}",
    }


class FixtureAPI:
    def __init__(self):
        self.posts = []
        self.calls = []
        self.run = {
            "id": RUN_ID,
            "workflow_id": WORKFLOW_ID,
            "path": retry.RELEASE_WORKFLOW,
            "head_sha": RELEASE_SHA,
            "head_branch": "v0.0.19",
            "status": "completed",
            "conclusion": "failure",
            "event": "push",
            "run_attempt": 1,
            "repository": {"full_name": retry.REPOSITORY},
            "head_repository": {"full_name": retry.REPOSITORY},
        }
        self.jobs = [
            job(10, retry.PREPARE_JOB, "success", runner_id=1, steps=[(retry.PROVENANCE_STEP, "success")]),
            job(11, "Apple Silicon / build", "success", runner_id=2),
            job(12, "Apple Silicon / smoke (bundled)", "success", runner_id=3),
            job(13, "Apple Silicon / smoke (plain)", "cancelled"),
            job(14, retry.PUBLISH_JOB, "skipped"),
        ]
        self.original_jobs = deepcopy(self.jobs)
        self.annotations = {13: [QUEUE_FAILURE, QUEUE_NOTICE]}
        self.tag_sha = RELEASE_SHA
        self.ancestry = {"status": "ahead", "merge_base_commit": {"sha": RELEASE_SHA}}
        self.extra_responses = {}

    def get(self, endpoint):
        self.calls.append(endpoint)
        response = {
            "": {"default_branch": "main"},
            RUN_PATH: self.run,
            "actions/workflows/release.yml": {"id": WORKFLOW_ID, "path": retry.RELEASE_WORKFLOW},
            "git/ref/tags/v0.0.19": {"object": {"type": "tag", "sha": TAG_OBJECT}},
            f"git/tags/{TAG_OBJECT}": {"object": {"type": "commit", "sha": self.tag_sha}},
            "branches/main": {"commit": {"sha": DEFAULT_SHA}},
            f"compare/{RELEASE_SHA}...{DEFAULT_SHA}?per_page=1": self.ancestry,
            f"{RUN_PATH}/attempts/1/jobs{PAGES}": {"jobs": self.original_jobs},
            f"{RUN_PATH}/attempts/{self.run['run_attempt']}/jobs{PAGES}": {"jobs": self.jobs},
            **{f"check-runs/{check_id}/annotations{PAGES}": data for check_id, data in self.annotations.items()},
            **self.extra_responses,
        }[endpoint]
        return deepcopy(response)

    def post(self, endpoint):
        self.posts.append(endpoint)


class RetryPolicyTests(unittest.TestCase):
    def setUp(self):
        self.api = FixtureAPI()

    def invoke(self, attempt=None, *, apply=False):
        with patch.dict(os.environ, {"GITHUB_STEP_SUMMARY": ""}), redirect_stdout(StringIO()) as output:
            retry.run_retry(self.api, RUN_ID, attempt, apply=apply)
        return output.getvalue()

    def test_retries_only_unassigned_job_and_its_dependents(self):
        output = self.invoke(1, apply=True)
        self.assertEqual(self.api.posts, ["actions/jobs/13/rerun"])
        self.assertIn("GitHub accepted", output)

    def test_multiple_infrastructure_failures_use_failed_jobs_endpoint(self):
        self.api.jobs[2] = job(
            12,
            "Apple Silicon / smoke (bundled)",
            "failure",
            runner_id=21,
            steps=[("Set up job", "success"), ("Cold start", "cancelled")],
        )
        self.api.annotations[12] = [DISCONNECTED_RUNNER]
        output = self.invoke(1, apply=True)
        self.assertEqual(self.api.posts, [f"{RUN_PATH}/rerun-failed-jobs"])
        self.assertIn("12, 13", output)

    def test_cancellation_without_platform_failure_is_not_retried(self):
        self.api.annotations[13] = [QUEUE_NOTICE]
        self.assertIn("no conclusive hosted runner failure", self.invoke(1, apply=True))
        self.assertEqual(self.api.posts, [])

    def test_workflow_cancellation_blocks_even_unassigned_job(self):
        self.api.run["conclusion"] = "cancelled"
        self.assertIn("did not finish with an eligible failure", self.invoke(1, apply=True))
        self.assertEqual(self.api.posts, [])

    def test_job_failure_with_a_real_failed_step_blocks_the_run(self):
        self.api.jobs[2] = job(
            12, "Apple Silicon / smoke (bundled)", "failure", runner_id=21,
            steps=[("Check downloaded artifact digest", "failure")],
        )
        self.api.annotations[12] = [DISCONNECTED_RUNNER]
        output = self.invoke(1, apply=True)
        self.assertIn("Job 12 has no conclusive hosted runner failure", output)
        self.assertIn("hosted runner failure: 13", output)
        self.assertEqual(self.api.posts, [])

    def test_unknown_failure_annotation_blocks_hosted_runner_evidence(self):
        self.api.jobs[3] = job(13, "Apple Silicon / smoke (plain)", "failure", runner_id=21)
        self.api.annotations[13] = [
            DISCONNECTED_RUNNER,
            {"annotation_level": "failure", "message": "The installer could not render its workspace."},
        ]
        self.assertIn("no conclusive hosted runner failure", self.invoke(1, apply=True))
        self.assertEqual(self.api.posts, [])

    def test_workflow_dispatch_accepts_only_the_default_branch(self):
        self.api.run.update(event="workflow_dispatch", head_branch="main")
        self.assertEqual(retry.decide(self.api, RUN_ID).job_ids, (13,))
        self.api.run["head_branch"] = "codex/optimize-release-actions"
        self.assertIn("default-branch", self.invoke(1, apply=True))
        self.assertEqual(self.api.posts, [])

    def test_fork_wrong_workflow_moved_tag_and_untrusted_ancestor_are_rejected(self):
        for change in ("fork", "workflow ID", "workflow path", "tag", "ancestor"):
            with self.subTest(change=change):
                self.api = FixtureAPI()
                if change == "fork":
                    self.api.run["head_repository"]["full_name"] = "other/bga-dsh-client"
                elif change == "workflow ID":
                    self.api.run["workflow_id"] += 1
                elif change == "workflow path":
                    self.api.run["path"] = ".github/workflows/verify.yml"
                elif change == "tag":
                    self.api.tag_sha = DEFAULT_SHA
                else:
                    self.api.ancestry["status"] = "diverged"
                self.assertTrue(retry.decide(self.api, RUN_ID, apply=True).blockers)
                self.invoke(1, apply=True)
                self.assertEqual(self.api.posts, [])

    def test_publishing_already_started_blocks_retry(self):
        self.api.jobs[-1] = job(14, retry.PUBLISH_JOB, "success", runner_id=4)
        self.assertIn("publishing job was not skipped", self.invoke(1, apply=True))
        self.assertEqual(self.api.posts, [])

    def test_first_two_attempts_only_and_stale_events(self):
        self.api.run["run_attempt"] = 2
        self.assertIn("newer Release attempt", self.invoke(1, apply=True))
        self.assertEqual(self.api.posts, [])
        self.invoke(2, apply=True)
        self.assertEqual(self.api.posts, ["actions/jobs/13/rerun"])
        self.api.run["run_attempt"] = 3
        self.assertIn("automatic retry limit", self.invoke(3, apply=True))
        self.assertEqual(self.api.posts, ["actions/jobs/13/rerun"])

    def test_second_attempt_can_reuse_the_original_provenance_step(self):
        self.api.run["run_attempt"] = 2
        self.api.jobs.pop(0)
        self.invoke(2, apply=True)
        self.assertEqual(self.api.posts, ["actions/jobs/13/rerun"])
        self.assertIn(f"{RUN_PATH}/attempts/1/jobs{PAGES}", self.api.calls)

    def test_dry_run_reports_old_failure_without_enabling_retry(self):
        self.api.run["run_attempt"] = 6
        old_attempt = dict(self.api.run, run_attempt=4)
        historical_jobs = deepcopy(self.api.jobs)
        historical_jobs[0]["steps"] = []
        self.api.original_jobs = historical_jobs
        self.api.extra_responses[f"{RUN_PATH}/attempts/4"] = old_attempt
        self.api.extra_responses[f"{RUN_PATH}/attempts/4/jobs{PAGES}"] = {"jobs": historical_jobs}
        output = self.invoke(4)
        self.assertIn("predates the automatic retry workflow", output)
        self.assertIn("automatic retry limit", output)
        self.assertIn("hosted runner failure: 13", output)
        self.assertEqual(self.api.posts, [])

    def test_no_automatic_retry_without_provenance_step(self):
        self.api.jobs[0]["steps"] = []
        self.assertIn("predates the automatic retry workflow", self.invoke(1, apply=True))
        self.assertEqual(self.api.posts, [])

    def test_dry_run_never_posts_even_when_a_retry_could_be_requested(self):
        self.assertIn("Dry run: a targeted retry would be eligible", self.invoke(1))
        self.assertEqual(self.api.posts, [])


if __name__ == "__main__":
    unittest.main()
