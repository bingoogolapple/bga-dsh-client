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

# Exercise DMG retries on Linux without a disk image tool or real delays.
export DMG_TEST_DIR
DMG_TEST_DIR=$(mktemp -d)
trap 'rm -rf "$DMG_TEST_DIR"' EXIT
export PATH="$DMG_TEST_DIR:$PATH"
printf '#!/bin/sh\nexit 0\n' > "$DMG_TEST_DIR/sleep"
cat > "$DMG_TEST_DIR/hdiutil" <<'MOCK'
#!/usr/bin/env bash
set -eu
[[ $1 == create ]]
log="$DMG_TEST_DIR/$SCENARIO"
printf x >> "$log"
printf partial > "${!#}"
case "$SCENARIO" in
  transient)
    if [[ $(cat "$log") == xx ]]; then
      printf complete > "${!#}"
      exit 0
    fi
    echo 'hdiutil: create failed - Resource busy'
    ;;
  persistent) echo 'hdiutil: create failed - Resource busy' >&2 ;;
  other) echo 'hdiutil: create failed - Permission denied' >&2 ;;
esac
exit 1
MOCK
chmod +x "$DMG_TEST_DIR/"{sleep,hdiutil}

output="$DMG_TEST_DIR/output.dmg"
SCENARIO=transient bash scripts/create-dmg.sh "$output" -format UDZO
[[ $(cat "$DMG_TEST_DIR/transient") == xx && $(cat "$output") == complete ]]
rm "$output"
for scenario in persistent other; do
  if SCENARIO=$scenario bash scripts/create-dmg.sh "$output" -format UDZO; then
    echo "Unexpected DMG success for $scenario" >&2
    exit 1
  fi
  [[ ! -e "$output" ]]
done
[[ $(cat "$DMG_TEST_DIR/persistent") == xxx && $(cat "$DMG_TEST_DIR/other") == x ]]
