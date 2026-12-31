#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
dest="${1:-build}"
opts=(-O)
sources=(Sources/*.swift)
name=收一收
if [[ "${2:-}" == --check ]]; then
    opts=(-Onone -D CHECK)
    sources+=(Tests/*.swift)
    name=MenuFoldCheck
fi
# Build and sign away from cloud-synced folders that attach FinderInfo.
tmp="$(mktemp -d "${TMPDIR:-/private/tmp}/menufold.XXXXXXXX")"
trap 'rm -rf "$tmp"' EXIT
app="$tmp/$name.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
if [[ ! -f Icon/AppIcon.icns || Icon/DrawIcon.swift -nt Icon/AppIcon.icns ]]; then
    /bin/sh Icon/build-icon.sh
fi
cp Icon/AppIcon.icns "$app/Contents/Resources/"
cp Info.plist "$app/Contents/"
if [[ "$name" == MenuFoldCheck ]]; then
    /usr/bin/plutil -replace CFBundleIdentifier -string local.shouyishou.MenuFold.HoverCheck "$app/Contents/Info.plist"
    /usr/bin/plutil -replace CFBundleName -string MenuFoldCheck "$app/Contents/Info.plist"
    /usr/bin/plutil -replace CFBundleDisplayName -string MenuFoldCheck "$app/Contents/Info.plist"
fi
plutil -lint "$app/Contents/Info.plist"
xcrun swiftc -target "$(uname -m)-apple-macosx26.0" -swift-version 5 -parse-as-library \
    "${opts[@]}" "${sources[@]}" -o "$app/Contents/MacOS/MenuFold"
codesign --force --sign - --timestamp=none "$app"
codesign --verify --strict "$app"
mkdir -p "$dest"
ditto --norsrc --noextattr "$app" "$dest/$name.app"
codesign --verify "$dest/$name.app"
echo "$dest/$name.app"
