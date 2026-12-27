"""Request bounded retries for confirmed GitHub-hosted Release runner failures."""

import argparse
from dataclasses import dataclass
import json
import os
from pathlib import Path
import re
import sys
from urllib.parse import quote
from urllib.request import Request, urlopen


REPOSITORY = "bingoogolapple/bga-dsh-client"
RELEASE_WORKFLOW = ".github/workflows/release.yml"
PREPARE_JOB = "校验发布版本"
PROVENANCE_STEP = "记录本次发布来源"
PUBLISH_JOB = "统一发布 GitHub Release"
MAX_RETRIES = 2
RETRYABLE_RUN_CONCLUSIONS = {"failure", "timed_out", "startup_failure"}
UNSUCCESSFUL_JOBS = RETRYABLE_RUN_CONCLUSIONS | {"cancelled"}
GOOD_JOB_CONCLUSIONS = {"success", "skipped", "neutral"}
FAILED_STEPS = {"failure", "timed_out", "startup_failure", "action_required"}
UNASSIGNED_RUNNER = "The job was not acquired by Runner of type hosted even after multiple attempts"
LOST_RUNNER = re.compile(
    r"The hosted runner(?:: [^\r\n]{1,150})? lost communication with the server(?:\..*)?",
    re.DOTALL,
)
SHA = re.compile(r"[0-9a-f]{40}")
RELEASE_TAG = re.compile(r"v[0-9]+\.[0-9]+\.[0-9]+(?:-[0-9A-Za-z.-]+)?(?:\+[0-9A-Za-z.-]+)?")


@dataclass(frozen=True)
class Decision:
    attempt: int
    job_ids: tuple[int, ...] = ()
    blockers: tuple[str, ...] = ()

    def rerun_endpoint(self, run_id):
        if self.blockers or not self.job_ids:
            return None
        if len(self.job_ids) == 1:
            return f"actions/jobs/{self.job_ids[0]}/rerun"
        return f"actions/runs/{run_id}/rerun-failed-jobs"


class GitHubAPI:
    def __init__(self, token):
        self.token = token

    def request(self, endpoint, method="GET"):
        url = f"https://api.github.com/repos/{REPOSITORY}"
        if endpoint:
            url += f"/{endpoint}"
        request = Request(
            url,
            data=b"{}" if method == "POST" else None,
            headers={
                "Accept": "application/vnd.github+json",
                "Authorization": f"Bearer {self.token}",
                "Content-Type": "application/json",
                "X-GitHub-Api-Version": "2022-11-28",
            },
            method=method,
        )
        with urlopen(request, timeout=20) as response:
            if method == "POST":
                if response.status != 201:
                    raise ValueError(f"Expected HTTP 201 from the rerun endpoint, got {response.status}")
                return None
            return json.load(response)

    def get(self, endpoint):
        return self.request(endpoint)

    def post(self, endpoint):
        self.request(endpoint, method="POST")


def get_pages(api, endpoint, field=None):
    results = []
    for page in range(1, 5):
        response = api.get(f"{endpoint}?per_page=100&page={page}")
        batch = response[field] if field else response
        if not isinstance(batch, list):
            raise ValueError("Expected a list from the GitHub REST API")
        results.extend(batch)
        if len(batch) < 100:
            return results
    raise ValueError("GitHub REST API response exceeded the expected page limit")


def tag_points_to(api, tag, sha):
    ref = api.get(f"git/ref/tags/{quote(tag, safe='')}")["object"]
    if ref["type"] == "tag" and SHA.fullmatch(ref["sha"]):
        ref = api.get(f"git/tags/{ref['sha']}")["object"]
    return ref["type"] == "commit" and ref["sha"] == sha


def trust_issue(api, run, run_id):
    if (
        run.get("id") != run_id
        or (run.get("repository") or {}).get("full_name") != REPOSITORY
        or (run.get("head_repository") or {}).get("full_name") != REPOSITORY
        or (run.get("path") or "").partition("@")[0] != RELEASE_WORKFLOW
    ):
        return "The run does not belong to this repository's Release workflow."
    workflow = api.get("actions/workflows/release.yml")
    if run.get("workflow_id") != workflow["id"] or workflow["path"] != RELEASE_WORKFLOW:
        return "The run does not match the registered Release workflow."

    sha = run.get("head_sha", "")
    if not SHA.fullmatch(sha):
        return "The Release commit SHA is invalid."
    default_branch = api.get("")["default_branch"]
    ref = run.get("head_branch", "")
    if run.get("event") == "push":
        if not RELEASE_TAG.fullmatch(ref) or not tag_points_to(api, ref, sha):
            return "The Release tag does not point to the run's original commit."
    elif run.get("event") != "workflow_dispatch" or ref != default_branch:
        return "Only Release tag pushes and default-branch manual runs are eligible."
    default_sha = api.get(f"branches/{quote(default_branch, safe='')}")["commit"]["sha"]
    if not SHA.fullmatch(default_sha):
        return "The default branch commit SHA is invalid."
    ancestry = api.get(f"compare/{sha}...{default_sha}?per_page=1")
    if ancestry["status"] not in {"ahead", "identical"} or ancestry["merge_base_commit"]["sha"] != sha:
        return "The Release commit is outside the default branch history."
    return None


def runner_failure(api, job):
    steps = job.get("steps")
    if not isinstance(steps, list) or any(step.get("conclusion") in FAILED_STEPS for step in steps):
        return False

    check_run_url = job.get("check_run_url") or ""
    check_run = re.fullmatch(
        rf"https://api\.github\.com/repos/{re.escape(REPOSITORY)}/check-runs/([1-9][0-9]*)",
        check_run_url,
    )
    if not check_run:
        return False
    annotations = get_pages(api, f"check-runs/{check_run[1]}/annotations")
    failures = [
        annotation.get("message", "").strip().removesuffix(".")
        for annotation in annotations
        if annotation.get("annotation_level") == "failure"
    ]
    if not failures:
        return False

    has_runner = bool(job.get("runner_id") or job.get("runner_name"))
    if not has_runner and not steps:
        return all(message == UNASSIGNED_RUNNER for message in failures)
    return (
        has_runner
        and job.get("conclusion") != "cancelled"
        and all(LOST_RUNNER.fullmatch(message) for message in failures)
    )


def has_provenance_step(jobs):
    return any(
        job["name"] == PREPARE_JOB
        and job["conclusion"] == "success"
        and any(
            step["name"] == PROVENANCE_STEP and step["conclusion"] == "success"
            for step in job["steps"]
        )
        for job in jobs
    )


def decide(api, run_id, attempt=None, *, apply=False):
    run_path = f"actions/runs/{run_id}"
    latest = api.get(run_path)
    attempt = attempt if attempt is not None else latest["run_attempt"]
    if apply and attempt != latest["run_attempt"]:
        return Decision(attempt, blockers=("A newer Release attempt already exists.",))
    run = latest if attempt == latest["run_attempt"] else api.get(f"{run_path}/attempts/{attempt}")
    issue = trust_issue(api, run, run_id)
    if issue:
        return Decision(attempt, blockers=(issue,))
    if run["status"] != "completed" or run["conclusion"] not in RETRYABLE_RUN_CONCLUSIONS:
        return Decision(attempt, blockers=("The Release attempt did not finish with an eligible failure.",))
    if run["run_attempt"] != attempt:
        return Decision(attempt, blockers=("The API returned a different Release attempt.",))

    jobs = get_pages(api, f"{run_path}/attempts/{attempt}/jobs", field="jobs")
    blockers = []
    opted_in = has_provenance_step(jobs)
    if not opted_in and attempt > 1:
        # Some attempt listings omit successful jobs reused from the original run.
        original_jobs = get_pages(api, f"{run_path}/attempts/1/jobs", field="jobs")
        opted_in = has_provenance_step(original_jobs)
    if not opted_in:
        blockers.append("The Release attempt predates the automatic retry workflow.")
    if attempt > MAX_RETRIES:
        blockers.append("The automatic retry limit has been reached.")
    if apply and blockers:
        return Decision(attempt, blockers=tuple(blockers))

    job_ids = []
    for job in jobs:
        if job["name"] == PUBLISH_JOB and job["conclusion"] != "skipped":
            blockers.append("The publishing job was not skipped.")
        elif job["status"] != "completed":
            blockers.append(f"Job {job['id']} has not finished.")
        elif job["conclusion"] not in GOOD_JOB_CONCLUSIONS:
            if job["conclusion"] in UNSUCCESSFUL_JOBS and runner_failure(api, job):
                job_ids.append(job["id"])
            else:
                blockers.append(f"Job {job['id']} has no conclusive hosted runner failure.")
    if not job_ids:
        blockers.append("No jobs qualify for a targeted retry.")
    return Decision(attempt, tuple(job_ids), tuple(blockers))


def run_retry(api, run_id, attempt=None, *, apply=False):
    decision = decide(api, run_id, attempt, apply=apply)
    endpoint = decision.rerun_endpoint(run_id)
    messages = [f"Release run {run_id}, attempt {decision.attempt}."]
    if decision.job_ids:
        messages.append("Jobs with a confirmed hosted runner failure: " + ", ".join(map(str, decision.job_ids)))
    messages.extend(decision.blockers)
    if endpoint and apply:
        latest = api.get(f"actions/runs/{run_id}")
        if latest["run_attempt"] != decision.attempt or latest["status"] != "completed":
            messages.append("The Release run changed before a retry could be requested.")
        elif latest["event"] == "push" and not tag_points_to(api, latest["head_branch"], latest["head_sha"]):
            messages.append("The Release tag changed before a retry could be requested.")
        else:
            api.post(endpoint)
            messages.append("GitHub accepted the targeted retry.")
    elif endpoint:
        messages.append("Dry run: a targeted retry would be eligible.")
    print("\n".join(messages))
    if summary := os.environ.get("GITHUB_STEP_SUMMARY"):
        with Path(summary).open("a", encoding="utf-8") as stream:
            stream.write("\n".join(f"- {message}" for message in messages) + "\n")


def positive_int(value):
    if not re.fullmatch(r"[1-9][0-9]{0,19}", value):
        raise argparse.ArgumentTypeError("Expected a positive numeric GitHub ID or attempt number")
    return int(value)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("run_id", type=positive_int)
    parser.add_argument("--attempt", type=positive_int)
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--apply", action="store_true")
    mode.add_argument("--dry-run", dest="apply", action="store_false")
    parser.set_defaults(apply=False)
    args = parser.parse_args()
    if args.apply and (os.environ.get("GITHUB_EVENT_NAME") != "workflow_run" or args.attempt is None):
        parser.error("--apply requires the original completed workflow_run event's attempt number")
    if os.environ.get("GITHUB_REPOSITORY") != REPOSITORY:
        parser.error("This script only handles Release runs in the source repository")
    try:
        run_retry(GitHubAPI(os.environ["GH_TOKEN"]), args.run_id, args.attempt, apply=args.apply)
    except (OSError, ValueError, KeyError) as error:
        print(f"Could not verify or retry the Release attempt: {error}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
