#!/bin/bash
# Publishes the GitHub release vVERSION with the text of release-notes/VERSION.md. Run by .github/workflows/release.yml
# on a pushed tag. A draft of that version is published as it is; a release already out is left alone.
# Usage: scripts/publish-release.sh VERSION
set -euo pipefail
cd "$(dirname "$0")/.."

version=${1:-}
if [[ ! $version =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
  echo "usage: scripts/publish-release.sh X.Y.Z" >&2
  exit 1
fi

project=$(sed -n 's/.*MARKETING_VERSION = \(.*\);/\1/p' VideoLib.xcodeproj/project.pbxproj | sort -u)
if [[ $project != "$version" ]]; then
  echo "The tag is for $version, but MARKETING_VERSION is: $project" >&2
  exit 1
fi

notes="release-notes/$version.md"
if [[ ! -s $notes ]]; then
  echo "No $notes: write it first." >&2
  exit 1
fi

title="КиноЗал для Apple TV $version"
drafts=$(gh release list --limit 1000 --json tagName,isDraft --jq '.[] | "\(.tagName) \(.isDraft)"')
if grep -qxF "v$version false" <<<"$drafts"; then
  echo "v$version is already out, nothing to do."
elif grep -qxF "v$version true" <<<"$drafts"; then
  gh release edit "v$version" --draft=false --latest --title "$title" --notes-file "$notes"
else
  gh release create "v$version" --verify-tag --latest --title "$title" --notes-file "$notes"
fi
