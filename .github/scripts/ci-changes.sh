#!/usr/bin/env bash
# Decide which Tests jobs a change needs. Fail open: any doubt runs every job.
set -euo pipefail

emit_all() {
  echo "flutter=true"
  echo "android=true"
  echo "ios=true"
}

if [[ "${EVENT_NAME:-}" != "pull_request" ]]; then
  emit_all
  exit 0
fi

if ! git rev-parse --verify --quiet 'HEAD^1' >/dev/null; then
  echo "Could not resolve the pull request base; running every job." >&2
  emit_all
  exit 0
fi

if ! git diff --name-only --no-renames 'HEAD^1' HEAD >"${RUNNER_TEMP:-/tmp}/changed-paths"; then
  echo "Could not diff the pull request; running every job." >&2
  emit_all
  exit 0
fi

flutter=false
android=false
ios=false
changed=0

while IFS= read -r path || [[ -n "$path" ]]; do
  [[ -n "$path" ]] || continue
  changed=1
  case "$path" in
    site/*|docs/*|fastlane/*|*.md|LICENSE)
      ;;
    android/*)
      android=true
      flutter=true
      ;;
    ios/*)
      ios=true
      flutter=true
      ;;
    lib/*|test/*|tool/*|pubspec.yaml|pubspec.lock|analysis_options.yaml|.github/*)
      flutter=true
      android=true
      ios=true
      ;;
    *)
      flutter=true
      android=true
      ios=true
      ;;
  esac
done <"${RUNNER_TEMP:-/tmp}/changed-paths"

if [[ "$changed" -eq 0 ]]; then
  emit_all
  exit 0
fi

echo "flutter=$flutter"
echo "android=$android"
echo "ios=$ios"
