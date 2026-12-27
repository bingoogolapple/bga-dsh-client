#!/usr/bin/env bash
# Usage: bash scripts/create-dmg.sh output.dmg <hdiutil create options>
set -euo pipefail

output="${1:?Missing output path}"
shift
if [[ -e "$output" || -L "$output" ]]; then
  echo "DMG already exists: $output" >&2
  exit 1
fi

# hdiutil may leave an incomplete image when a hosted Mac reports a busy
# device. Keep each attempt separate, without detaching unrelated volumes.
work="$(mktemp -d "$(dirname "$output")/.create-dmg.XXXXXXXX")"
trap 'rm -rf "$work"' EXIT
for attempt in 1 2 3; do
  image="$work/$attempt.dmg"
  if LC_ALL=C hdiutil create "$@" "$image" >"$work/log" 2>&1; then
    cat "$work/log"
    mv "$image" "$output"
    exit 0
  else
    status=$?
  fi
  cat "$work/log" >&2
  if [[ $attempt == 3 ]] || ! grep -Fxq 'hdiutil: create failed - Resource busy' "$work/log"; then
    exit "$status"
  fi
  echo "Retrying DMG creation after a busy device (attempt $((attempt + 1))/3)" >&2
  sleep "$((attempt * 10))"
done
