#!/bin/bash
# Makes a draft GitHub release of the version set in the project, with the text of release-notes/VERSION.md.
# Run by .github/workflows/release.yml. Publishes nothing, and leaves a release or a draft that is already there alone.
set -euo pipefail
cd "$(dirname "$0")/.."

versions=$(sed -n 's/.*MARKETING_VERSION = \(.*\);/\1/p' VideoLib.xcodeproj/project.pbxproj | sort -u)
if [[ ! $versions =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
  echo "MARKETING_VERSION must be one X.Y.Z in every target, found: $versions" >&2
  exit 1
fi

notes="release-notes/$versions.md"
if [[ ! -s $notes ]]; then
  echo "No $notes: write it, or set the version it is for." >&2
  exit 1
fi

tags=$(gh release list --limit 1000 --json tagName --jq '.[].tagName')
if grep -qxF "v$versions" <<<"$tags"; then
  echo "v$versions is already there, nothing to do."
  exit 0
fi

gh release create "v$versions" --draft --target "$(git rev-parse HEAD)" \
  --title "КиноЗал для Apple TV $versions" --notes-file "$notes"
