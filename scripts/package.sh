#!/bin/bash
set -euo pipefail
task_root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$task_root"
bash scripts/build.sh --universal
task_app="$task_root/dist/HyperSpace.app"
task_version="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$task_app/Contents/Info.plist")"
task_name="HyperSpace-$task_version-universal"
task_staging="$(mktemp -d "$task_root/.build/distribution.XXXXXX")"
trap 'rm -rf "$task_staging"' EXIT
mkdir "$task_staging/image"
/usr/bin/ditto --norsrc --noextattr "$task_app" "$task_staging/image/HyperSpace.app"
cp "$task_root/INSTALL.txt" "$task_staging/image/INSTALL.txt"
ln -s /Applications "$task_staging/image/Applications"
/usr/bin/codesign --verify --strict --all-architectures "$task_staging/image/HyperSpace.app"
/usr/bin/hdiutil create -volname "HyperSpace $task_version" -srcfolder "$task_staging/image" \
    -fs HFS+ -format UDZO -ov "$task_staging/$task_name.dmg"
/usr/bin/ditto -c -k --norsrc --noextattr --keepParent "$task_staging/image/HyperSpace.app" "$task_staging/$task_name.zip"
/usr/bin/hdiutil verify "$task_staging/$task_name.dmg"
mv -f "$task_staging/$task_name.dmg" "$task_root/dist/$task_name.dmg"
mv -f "$task_staging/$task_name.zip" "$task_root/dist/$task_name.zip"
cp "$task_root/INSTALL.txt" "$task_root/dist/INSTALL.txt"
cp "$task_root/dist/$task_name.zip" "$task_root/dist/HyperSpace.zip"
(cd "$task_root/dist" && /usr/bin/shasum -a 256 "$task_name.dmg" "$task_name.zip" INSTALL.txt > "$task_name.sha256")
echo "Packaged: $task_root/dist/$task_name.dmg"
echo "ZIP alternative: $task_root/dist/$task_name.zip"
