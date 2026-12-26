#!/bin/bash
# Rebuild only this standalone client. No model or web service required.
set -euo pipefail
cd "$(dirname "$0")/.."
configuration=release
if [[ "$*" == "--debug" ]]; then configuration=debug; fi
swift build -c "$configuration" -j 2
bin="$(swift build -c "$configuration" --show-bin-path)"
stage="$(mktemp -d "$PWD/.build/pack.XXXXXXXX")"
trap 'rm -rf -- "$stage"' EXIT
app="$stage/TELL.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" dist
install -m 755 "$bin/TELL" "$app/Contents/MacOS/TELL"
install -m 644 Info.plist "$app/Contents/Info.plist"
for resource in Sky.jpg Lift.wav Send.wav Review.wav TELL.icns; do
    install -m 644 "Assets/$resource" "$app/Contents/Resources/$resource"
done
plutil -lint "$app/Contents/Info.plist"
codesign --force --sign - --timestamp=none "$app"
codesign --verify --strict --deep "$app"
/usr/bin/ditto -c -k --keepParent "$app" "$stage/TELL-Mac.zip"
if [[ -e dist/TELL.app ]]; then mv dist/TELL.app "$stage/previous.app"; fi
mv "$app" dist/TELL.app
mv "$stage/TELL-Mac.zip" dist/TELL-Mac.zip
printf '%s\n' "$PWD/dist/TELL.app"
