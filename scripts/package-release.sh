#!/usr/bin/env bash
# Builds the files of a NookBar GitHub release from a source tree (SPEC-FURL-2026-11-30-001, ADR-FURL-2026-11-30-001).
# For each of arm64, x86_64 and universal it makes one Release archive with xcodebuild archive, ARCHS set and signed ad
# hoc whatever Config/Local.xcconfig names, as make measure builds. It checks each app with scripts/check-dist-app.sh
# and with the source tree's own scripts/check-release-bundle.sh. Then it packs each app as NookBar_X.Y.Z_<arch>.dmg, the
# app beside a link to /Applications, and as NookBar_X.Y.Z_<arch>.zip; it mounts each disk image and unpacks each zip to
# check the app inside, and last writes SHA256SUMS.txt. The files reach --out only once every build and check passed.
# The Release workflow runs it on a tag; make dist runs it on this checkout.
#   scripts/package-release.sh --source <dir> --out <dir> [--version X.Y.Z] [--arch arm64|x86_64|universal]...
# --out must be missing or empty. --version, which the workflow takes from the tag, stops the run before any build when
# the project names another version; without it the project's version names the files. --arch, once or more, builds
# only those, in the order arm64 x86_64 universal by default. The archives share one DerivedData folder, so the
# universal one reuses the objects of the other two. Xcode registers each app it builds with Launch Services, so the
# script unregisters every copy it made as it removes its work folder. It exits 1 when a build or a check fails and 2 on
# a wrong argument.
set -euo pipefail

here="$(cd -P "$(dirname "$0")" && pwd)"
LSREGISTER=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
# xcode-select may point at the Command Line Tools, which have no xcodebuild: use Xcode, as the Makefile does.
if [[ -z "${DEVELOPER_DIR:-}" && -d /Applications/Xcode.app/Contents/Developer ]]; then
  export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
fi

usage() {
  echo "usage: scripts/package-release.sh --source <dir> --out <dir> [--version X.Y.Z] [--arch arm64|x86_64|universal]..." >&2
  exit 2
}

source_dir="" out="" version="" archs=()
while (($#)); do
  (($# >= 2)) || usage
  case "$1" in
    --source) source_dir="$2" ;;
    --out) out="$2" ;;
    --version) version="$2" ;;
    --arch)
      case "$2" in
        arm64 | x86_64 | universal) archs+=("$2") ;;
        *) usage ;;
      esac
      ;;
    *) usage ;;
  esac
  shift 2
done
[[ -n "$source_dir" && -d "$source_dir/NookBar.xcodeproj" && -n "$out" ]] || usage
for tool in xcodebuild hdiutil ditto shasum codesign lipo python3 /usr/libexec/PlistBuddy; do
  command -v "$tool" >/dev/null || {
    echo "package-release: $tool is missing" >&2
    exit 2
  }
done
[[ -z "$version" || "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || usage
((${#archs[@]})) || archs=(arm64 x86_64 universal)
if [[ -e "$out" && -n "$(ls -A "$out")" ]]; then
  echo "package-release: $out is not empty" >&2
  exit 2
fi
mkdir -p "$out"
source_dir="$(cd -P "$source_dir" && pwd)"
out="$(cd -P "$out" && pwd)"

work="$(mktemp -d "${TMPDIR:-/tmp}/nookbar-dist.XXXXXX")"
work="$(cd -P "$work" && pwd)"
cleanup() {
  local mount app
  for mount in "$work"/mount-*; do
    if [[ -d "$mount" ]]; then hdiutil detach -force "$mount" >/dev/null 2>&1 || true; fi
  done
  if [[ -x "$LSREGISTER" ]]; then
    while IFS= read -r -d '' app; do
      "$LSREGISTER" -u "$app" >/dev/null 2>&1 || true
    done < <(find "$work" -name NookBar.app -type d -prune -print0 2>/dev/null)
  fi
  rm -rf "$work"
}
trap cleanup EXIT
# bash 3.2 may end on SIGTERM, SIGHUP or SIGINT without running the EXIT trap: exit through it instead.
trap 'exit 130' INT
trap 'exit 143' TERM HUP

project=(-project "$source_dir/NookBar.xcodeproj" -scheme NookBar -configuration Release)
xcode="$(xcodebuild -version)"
echo "package-release: ${xcode%%$'\n'*}, building $source_dir for ${archs[*]}"

# The version the project names, read before any build: a tag whose project names another version stops here.
if ! settings="$(xcodebuild "${project[@]}" -showBuildSettings 2>"$work/settings.err")"; then
  cat "$work/settings.err" >&2
  echo "package-release: xcodebuild could not read the project's build settings" >&2
  exit 1
fi
named="$(printf '%s\n' "$settings" | awk '$1 == "MARKETING_VERSION" && !seen { print $3; seen = 1 }')"
if [[ -z "$named" ]]; then
  echo "package-release: the project names no MARKETING_VERSION" >&2
  exit 1
fi
if [[ -n "$version" && "$named" != "$version" ]]; then
  echo "package-release: the project names version $named, not $version" >&2
  exit 1
fi
version="$named"

apps=()
for arch in "${archs[@]}"; do
  if [[ "$arch" == universal ]]; then build_archs="arm64 x86_64"; else build_archs="$arch"; fi
  archive="$work/NookBar-$arch.xcarchive"
  log="$work/archive-$arch.log"
  echo "package-release: archiving $arch"
  if ! xcodebuild "${project[@]}" -destination 'generic/platform=macOS' -derivedDataPath "$work/DerivedData" \
    -archivePath "$archive" ARCHS="$build_archs" ONLY_ACTIVE_ARCH=NO CODE_SIGN_IDENTITY=- DEVELOPMENT_TEAM= \
    archive >"$log" 2>&1; then
    grep -E 'error:|\*\* ARCHIVE FAILED' "$log" >&2 || tail -n 40 "$log" >&2
    echo "package-release: the $arch archive failed" >&2
    exit 1
  fi
  app="$archive/Products/Applications/NookBar.app"
  if [[ ! -d "$app" ]]; then
    echo "package-release: the $arch archive holds no NookBar.app" >&2
    exit 1
  fi
  "$here/check-dist-app.sh" "$app" "$version" "$arch" || exit 1
  "$source_dir/scripts/check-release-bundle.sh" "$app" || exit 1
  apps+=("$arch=$app")
done

packed="$work/packed"
mkdir "$packed"
for entry in "${apps[@]}"; do
  arch="${entry%%=*}" app="${entry#*=}"
  echo "package-release: packing $arch"
  stage="$work/stage-$arch"
  mkdir "$stage"
  ditto "$app" "$stage/NookBar.app"
  ln -s /Applications "$stage/Applications"
  dmg="$packed/NookBar_${version}_${arch}.dmg"
  # GitHub's macOS runners sometimes answer hdiutil create with "Resource busy": three tries.
  for attempt in 1 2 3; do
    if hdiutil create -volname "NookBar $version" -srcfolder "$stage" -fs HFS+ -format UDZO -imagekey zlib-level=9 \
      -ov "$dmg" >"$work/hdiutil-$arch.log" 2>&1; then
      break
    fi
    if ((attempt == 3)); then
      cat "$work/hdiutil-$arch.log" >&2
      echo "package-release: hdiutil could not make the $arch disk image" >&2
      exit 1
    fi
    sleep 5
  done
  if ! hdiutil verify "$dmg" >/dev/null 2>&1; then
    echo "package-release: the $arch disk image does not verify" >&2
    exit 1
  fi

  mount="$work/mount-$arch"
  mkdir "$mount"
  hdiutil attach -readonly -nobrowse -noautoopen -mountpoint "$mount" "$dmg" >/dev/null
  entries="$(cd "$mount" && ls | sort | tr '\n' ' ')"
  link="$(readlink "$mount/Applications" || true)"
  signed=yes
  codesign --verify --deep --strict "$mount/NookBar.app" 2>/dev/null || signed=no
  if [[ -x "$LSREGISTER" ]]; then "$LSREGISTER" -u "$mount/NookBar.app" >/dev/null 2>&1 || true; fi
  hdiutil detach "$mount" >/dev/null 2>&1 || hdiutil detach -force "$mount" >/dev/null
  if [[ "$entries" != "Applications NookBar.app " || "$link" != /Applications || "$signed" != yes ]]; then
    echo "package-release: the $arch disk image holds ${entries:-nothing}, its Applications link points to" \
      "${link:-nothing}, and its app's signature verifies: $signed" >&2
    exit 1
  fi

  zip="$packed/NookBar_${version}_${arch}.zip"
  ditto -c -k --keepParent "$app" "$zip"
  unpacked="$work/unzip-$arch"
  mkdir "$unpacked"
  ditto -x -k "$zip" "$unpacked"
  if [[ "$(cd "$unpacked" && ls -A)" != NookBar.app ]] || ! codesign --verify --deep --strict "$unpacked/NookBar.app" 2>/dev/null; then
    echo "package-release: the $arch zip holds more than a NookBar.app with a valid signature" >&2
    exit 1
  fi
done

mv "$packed"/* "$out"/
(cd "$out" && shasum -a 256 NookBar_"$version"_*.dmg NookBar_"$version"_*.zip >SHA256SUMS.txt &&
  shasum -a 256 -c SHA256SUMS.txt >/dev/null)
echo "package-release: NookBar $version in $out:"
for file in "$out"/*; do
  printf '  %6s  %s\n' "$(du -h "$file" | cut -f 1)" "${file##*/}"
done
