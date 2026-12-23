#!/bin/bash
# Archive the checkout this script lives in and upload it to TestFlight.
# Usage: scripts/release_testflight.sh [--version X.Y.Z] [--commit <sha>] [--export-only]
#   --version      marketing version for this build (default: the one in the project)
#   --commit       first move the current branch to this commit (fast-forward, or reset if it diverged)
#   --export-only  write a signed .ipa instead of uploading; no tag
# Signing is automatic with the account signed in to Xcode. Output goes to build/release/<build>/.
# Environment: RELEASE_JOBS (xcodebuild -jobs), RELEASE_DERIVED_DATA (xcodebuild -derivedDataPath).
set -euo pipefail

cd "$(dirname "$0")/.."
readonly script=scripts/release_testflight.sh
readonly project=pass.xcodeproj/project.pbxproj

die() { echo "error: $*" >&2; exit 1; }

require_clean() {
  [ -z "$(git status --porcelain --untracked-files=no)" ] || die "the checkout has uncommitted changes"
}

move_branch() {
  local target="$1" branch old
  branch=$(git symbolic-ref --quiet --short HEAD) || die "--commit needs a branch, HEAD is detached"
  old=$(git rev-parse HEAD)
  if git merge-base --is-ancestor HEAD "$target"; then
    git merge --ff-only "$target"
  else
    echo "$branch has commits that are not in $target and drops them:"
    git log --oneline "$target..HEAD"
    git reset --keep "$target"
    echo "To undo: git reset --keep $old"
  fi
}

# The stamp holds the hash of the build script that produced the framework next to it.
build_if_changed() {
  local builder="$1" framework="$2" stamp hash
  stamp="$(dirname "$framework")/.$(basename "$builder").stamp"
  hash=$(git hash-object "$builder")
  if [ -d "$framework" ] && [ "$(cat "$stamp" 2>/dev/null)" = "$hash" ]; then
    echo "$framework is up to date"
    return
  fi
  rm -f "$stamp"
  "$builder"
  echo "$hash" > "$stamp"
}

write_export_options() {
  cat > "$1" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>method</key>
  <string>app-store-connect</string>
  <key>destination</key>
  <string>$2</string>
  <key>signingStyle</key>
  <string>automatic</string>
  <key>manageAppVersionAndBuildNumber</key>
  <false/>
</dict>
</plist>
PLIST
}

archive_property() {
  /usr/libexec/PlistBuddy -c "Print :ApplicationProperties:$2" "$1/Info.plist"
}

# In a function, so that bash has read all of it before --commit replaces this file.
main() {
  local version='' commit='' destination=upload
  while [ $# -gt 0 ]; do
    case "$1" in
      --version) [ $# -ge 2 ] || die "--version needs a value"; version="$2"; shift 2 ;;
      --commit) [ $# -ge 2 ] || die "--commit needs a value"; commit="$2"; shift 2 ;;
      --export-only) destination="export"; shift ;;
      -h|--help) sed -n '2,8p' "$script"; exit 0 ;;
      *) echo "unknown argument: $1" >&2; exit 2 ;;
    esac
  done

  require_clean

  if [ -n "$commit" ]; then
    local target
    target=$(git rev-parse --verify --quiet "$commit^{commit}") || die "unknown commit: $commit"
    git cat-file -e "$target:$script" 2>/dev/null || die "$commit has no $script"
    move_branch "$target"
    # Continue with the script of that commit.
    local args=()
    [ -z "$version" ] || args+=(--version "$version")
    [ "$destination" = upload ] || args+=(--export-only)
    exec "$script" ${args[@]+"${args[@]}"}
  fi

  build_if_changed scripts/libgit2_build.sh libgit2/dist/libgit2.xcframework
  build_if_changed scripts/gopenpgp_build.sh go/dist/Gopenpgp.xcframework

  local build out archive
  build=$(date +%Y%m%d.%H%M)
  out="build/release/$build"
  archive="$out/pass.xcarchive"
  mkdir -p "$out"

  # The library builds can take minutes, and the trap discards changes made to the project meanwhile.
  require_clean
  trap 'git restore "$project"' EXIT
  trap 'exit 130' INT
  trap 'exit 143' TERM HUP
  if [ -n "$version" ]; then
    scripts/bump_version.sh --build "$build" --version "$version"
  else
    scripts/bump_version.sh --build "$build"
  fi

  local options=(-allowProvisioningUpdates)
  local build_options=()
  [ -z "${RELEASE_JOBS:-}" ] || build_options+=(-jobs "$RELEASE_JOBS")
  [ -z "${RELEASE_DERIVED_DATA:-}" ] || build_options+=(-derivedDataPath "$RELEASE_DERIVED_DATA")

  echo "Archiving (log: $out/archive.log)"
  xcodebuild archive -project pass.xcodeproj -scheme pass -configuration Release \
    -destination 'generic/platform=iOS' -archivePath "$archive" \
    "${options[@]}" ${build_options[@]+"${build_options[@]}"} > "$out/archive.log" 2>&1 \
    || { grep -E 'error:' "$out/archive.log" >&2 || true; die "archive failed, see $out/archive.log"; }

  version=$(archive_property "$archive" CFBundleShortVersionString)
  [ "$(archive_property "$archive" CFBundleVersion)" = "$build" ] || die "the archive does not have build number $build"

  echo "Exporting (destination: $destination, log: $out/export.log)"
  write_export_options "$out/ExportOptions.plist" "$destination"
  xcodebuild -exportArchive -archivePath "$archive" -exportPath "$out/export" \
    -exportOptionsPlist "$out/ExportOptions.plist" "${options[@]}" > "$out/export.log" 2>&1 \
    || { grep -E 'error:' "$out/export.log" >&2 || true; die "export failed, see $out/export.log"; }

  if [ "$destination" = export ]; then
    echo "Exported $version ($build) to $out/export, nothing was uploaded"
    return
  fi

  git tag "v$version-$build"
  echo "Uploaded $version ($build), tagged v$version-$build"
  echo "App Store Connect: https://appstoreconnect.apple.com/apps"
  local notes="docs/release-notes-$version.md"
  if [ -f "$notes" ]; then
    echo "Release notes ($notes):"
    cat "$notes"
  else
    echo "No release notes: $notes does not exist"
  fi
}

main "$@"
exit
