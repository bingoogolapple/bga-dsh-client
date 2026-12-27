#!/usr/bin/env bash
# Fast offline checks for the release scripts. Run in the shared Linux job.
set -euo pipefail
cd "$(dirname "$0")/.."

for file in scripts/*.sh; do
  bash -n "$file"
done

python3 -B scripts/test-retry-release.py
python3 - <<'PY'
from pathlib import Path
import runpy
from tempfile import TemporaryDirectory

artifacts = runpy.run_path("scripts/release-artifacts.py")
version = "1.2.3"
names = artifacts["expected_names"](version)
assert len(names) == 12
assert names.isdisjoint(artifacts["expected_names"]("1.2.4"))


def reject(directory, reason):
    try:
        artifacts["validate"](directory, names)
    except ValueError:
        return
    raise AssertionError(f"Expected rejection of {reason}")


with TemporaryDirectory() as tmp:
    directory = Path(tmp)
    for name in names:
        (directory / name).write_bytes(b"installer")
    artifacts["validate"](directory, names)

    (directory / "extra").write_bytes(b"extra")
    reject(directory, "unexpected file")
    (directory / "extra").unlink()
    item, other = sorted(directory.iterdir())[:2]
    item.unlink()
    reject(directory, "missing installer")
    item.touch()
    reject(directory, "empty installer")
    item.unlink()
    item.symlink_to(other)
    reject(directory, "symlink")
PY
