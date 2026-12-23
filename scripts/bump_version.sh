#!/bin/bash
# Set the build number and, optionally, the marketing version of every target.
# Usage: scripts/bump_version.sh [--build N] [--version X.Y.Z]
# Default build number: <yyyymmdd>.<hhmm>, which always increases.
set -euo pipefail

cd "$(dirname "$0")/.."
project=pass.xcodeproj/project.pbxproj

build=$(date +%Y%m%d.%H%M)
version=
while [ $# -gt 0 ]; do
  case "$1" in
    --build) build="$2"; shift 2 ;;
    --version) version="$2"; shift 2 ;;
    -h|--help) sed -n '2,4p' "$0"; exit 0 ;;
    *) echo "unknown argument: $1" >&2; exit 2 ;;
  esac
done

[[ "$build" =~ ^[0-9]+(\.[0-9]+){0,2}$ ]] || { echo "build must be up to 3 dot-separated integers: $build" >&2; exit 2; }
[ -z "$version" ] || [[ "$version" =~ ^[0-9]+(\.[0-9]+){0,2}$ ]] || { echo "version must be X[.Y[.Z]]: $version" >&2; exit 2; }

if ! git diff --quiet -- "$project"; then
  echo "$project has uncommitted changes; commit or restore them first" >&2
  exit 1
fi

old_build=$(grep -m1 -oE 'CURRENT_PROJECT_VERSION = [0-9.]+;' "$project" | grep -oE '[0-9][0-9.]*[0-9]|[0-9]')
old_version=$(grep -m1 -oE 'MARKETING_VERSION = [0-9.]+;' "$project" | grep -oE '[0-9][0-9.]*[0-9]|[0-9]')

sed -i '' -E "s/(CURRENT_PROJECT_VERSION = )[0-9.]+;/\1$build;/" "$project"
[ -z "$version" ] || sed -i '' -E "s/(MARKETING_VERSION = )[0-9.]+;/\1$version;/" "$project"

echo "build:   $old_build -> $build"
echo "version: $old_version -> ${version:-$old_version}"
echo "After archiving: git restore $project"
