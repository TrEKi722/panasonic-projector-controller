#!/bin/bash
# bash build.sh       Build ProjectorBar, install it in ~/Applications and open it.
# bash build.sh dmg   Build dist/ProjectorBar.dmg to install on other Macs.
#
# Optional environment variables:
#   SIGN_IDENTITY  Code-signing identity (default: ad hoc).
#   UNIVERSAL=1    Build for both Apple silicon and Intel. Needs full Xcode.
set -euo pipefail
cd "$(dirname "$0")"

mode="${1:-install}"
case "$mode" in
    install | dmg) ;;
    *) echo "Usage: bash build.sh [dmg]"; exit 1 ;;
esac

if ! xcode-select -p >/dev/null 2>&1; then
    echo "Apple's command line tools are needed. Run: xcode-select --install"
    echo "When that finishes, run this script again."
    exit 1
fi

flags=(-c release --product ProjectorBar)
if [ "${UNIVERSAL:-0}" = 1 ]; then
    flags+=(--arch arm64 --arch x86_64)
fi
swift build "${flags[@]}"
binary="$(swift build "${flags[@]}" --show-bin-path)/ProjectorBar"

app="dist/ProjectorBar.app"
rm -rf dist
mkdir -p "$app/Contents/MacOS"
cp "$binary" "$app/Contents/MacOS/"
cp Info.plist "$app/Contents/"
codesign --force --sign "${SIGN_IDENTITY:--}" "$app"

if [ "$mode" = dmg ]; then
    mkdir dist/dmg
    cp -R "$app" dist/dmg/
    ln -s /Applications dist/dmg/Applications
    hdiutil create -volname ProjectorBar -srcfolder dist/dmg -format UDZO -ov dist/ProjectorBar.dmg
    rm -rf dist/dmg
    echo "Created $PWD/dist/ProjectorBar.dmg"
else
    installed="$HOME/Applications/ProjectorBar.app"
    pkill -x ProjectorBar || true
    mkdir -p "$HOME/Applications"
    rm -rf "$installed"
    cp -R "$app" "$installed"
    open "$installed"
    echo "Installed $installed. Look for the projector icon in the menu bar."
fi
