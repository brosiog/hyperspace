#!/bin/bash
set -euo pipefail
task_root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$task_root"
task_app="$task_root/dist/HyperSpace.app"
task_version="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$task_app/Contents/Info.plist")"
task_name="HyperSpace-$task_version-universal"
task_test="$(mktemp -d "$task_root/.build/package-test.XXXXXX")"
task_mounted=false
task_cleanup() {
    if [ "$task_mounted" = true ]; then
        /usr/bin/hdiutil detach "$task_test/mount" || return 1
    fi
    rm -rf "$task_test"
}
trap task_cleanup EXIT
(cd dist && /usr/bin/shasum -a 256 -c "$task_name.sha256")
/usr/bin/hdiutil verify "$task_root/dist/$task_name.dmg"
/usr/bin/unzip -t "$task_root/dist/$task_name.zip"
/usr/bin/ditto -x -k "$task_root/dist/$task_name.zip" "$task_test/zip"
mkdir "$task_test/mount"
/usr/bin/hdiutil attach -readonly -nobrowse -mountpoint "$task_test/mount" "$task_root/dist/$task_name.dmg"
task_mounted=true
test "$(readlink "$task_test/mount/Applications")" = /Applications
cmp INSTALL.txt "$task_test/mount/INSTALL.txt"
/usr/bin/ditto --norsrc --noextattr "$task_test/mount/HyperSpace.app" "$task_test/installed/HyperSpace.app"
task_requirement="$(/usr/bin/codesign -d -r- "$task_app" 2>/dev/null | /usr/bin/sed 's/^designated => //')"
test -n "$task_requirement"
for task_copy in "$task_app" "$task_test/mount/HyperSpace.app" "$task_test/zip/HyperSpace.app" "$task_test/installed/HyperSpace.app"; do
    /usr/bin/codesign --verify --strict --all-architectures -R "=$task_requirement" "$task_copy"
    for task_arch in arm64 x86_64; do
        /usr/bin/lipo "$task_copy/Contents/MacOS/HyperSpace" -verify_arch "$task_arch"
    done
    diff -r "$task_app" "$task_copy"
    find "$task_copy" -type f | sed "s|^$task_copy/||" | LC_ALL=C sort > "$task_test/files"
    printf '%s\n' Contents/Info.plist Contents/MacOS/HyperSpace Contents/Resources/AppIcon.icns Contents/_CodeSignature/CodeResources | LC_ALL=C sort > "$task_test/expected"
    cmp "$task_test/expected" "$task_test/files"
    test -z "$(find "$task_copy" -type l -print)"
done
cmp "$task_root/dist/HyperSpace.zip" "$task_root/dist/$task_name.zip"
/usr/bin/lipo -info "$task_app/Contents/MacOS/HyperSpace"
/usr/bin/xcrun vtool -show-build "$task_app/Contents/MacOS/HyperSpace"
/usr/bin/otool -L "$task_app/Contents/MacOS/HyperSpace"
/usr/bin/codesign -d -r- "$task_app"
echo "PASS: checksums, DMG, ZIP, copied installation, both architectures, signatures, identity, and app payload allowlist."
