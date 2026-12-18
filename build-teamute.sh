#!/bin/zsh
set -euo pipefail

script_dir=${0:A:h}
app_path="$script_dir/build/Teamute.app"
signing_identity="${TEAMUTE_SIGNING_IDENTITY:-}"
module_cache=/tmp/teamute-app-clang-module-cache
mkdir -p "$script_dir/build"
stage_root="$(mktemp -d "$script_dir/build/.teamute.XXXXXX")"
stage_app="$stage_root/Teamute.app"
binary_path="$stage_app/Contents/MacOS/Teamute"
trap 'rm -rf "$stage_root"' EXIT

identities="$(security find-identity -v -p codesigning 2>/dev/null || true)"
resolved_identity=""
if [[ -n "$signing_identity" ]]; then
  resolved_identity="$(print -r -- "$identities" | awk -v req="$signing_identity" '
    $2 ~ /^[0-9A-Fa-f]{40}$/ {
      if (toupper($2) == toupper(req)) { print $2; exit }
      if (match($0, /"[^"]+"/)) {
        name = substr($0, RSTART + 1, RLENGTH - 2)
        if (name == req) { print $2; exit }
      }
    }
  ')"
  if [[ -z "$resolved_identity" ]]; then
    echo "Requested signing identity is unavailable: $signing_identity" >&2
    exit 1
  fi
else
  for pattern in '"Teamute Local Signing"' '"Apple Development: ' '"Developer ID Application: '; do
    resolved_identity="$(print -r -- "$identities" | awk -v pat="$pattern" '
      $2 ~ /^[0-9A-Fa-f]{40}$/ && index($0, pat) { print $2; exit }
    ')"
    [[ -n "$resolved_identity" ]] && break
  done
  if [[ -z "$resolved_identity" ]]; then
    echo "No valid code-signing identity found (expected \"Teamute Local Signing\", Apple Development, or Developer ID Application)." >&2
    echo "Create a local self-signed identity (see DEVELOPING.md) or set TEAMUTE_SIGNING_IDENTITY." >&2
    exit 1
  fi
fi
identity_name="$(print -r -- "$identities" | awk -v id="$resolved_identity" '
  $2 == id {
    if (match($0, /"[^"]+"/)) {
      print substr($0, RSTART + 1, RLENGTH - 2)
      exit
    }
  }
')"
echo "Signing with: ${identity_name:-$resolved_identity}"

mkdir -p "$stage_app/Contents/MacOS" "$module_cache"
cp "$script_dir/Teamute/Info.plist" "$stage_app/Contents/Info.plist"
mkdir -p "$stage_app/Contents/Resources"
cp "$script_dir/Teamute/Teamute.icns" "$stage_app/Contents/Resources/Teamute.icns"
target_arch="$(uname -m)"
swiftc -parse-as-library -target "${target_arch}-apple-macosx13.0" \
  -Xcc "-fmodules-cache-path=$module_cache" \
  -framework AppKit -framework ApplicationServices -framework Carbon -framework CoreGraphics \
  -framework ServiceManagement \
  "$script_dir/Teamute/Teamute.swift" -o "$binary_path"
codesign --force --sign "$resolved_identity" --timestamp=none "$stage_app"
codesign --verify --strict "$stage_app"
if [[ -e "$app_path" ]]; then chmod -R u+w "$app_path"; rm -rf "$app_path"; fi
mv "$stage_app" "$app_path"
chmod -R a-w "$app_path"
codesign --display --requirements - "$app_path" 2>&1 | sed -n 's/^designated => /Designated requirement: /p'
echo "Built: $app_path"
echo "Install/update: ./install-teamute.sh"
