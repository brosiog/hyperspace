#!/bin/bash
set -euo pipefail
task_root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$task_root"
task_universal=false
if [ "${1:-}" = "--universal" ] && [ "$#" -eq 1 ]; then
    task_universal=true
elif [ "$#" -ne 0 ]; then
    echo "Usage: bash scripts/build.sh [--universal]" >&2
    exit 1
fi
if ! /usr/bin/xcrun --find swift >/dev/null 2>&1; then
    echo "Apple’s Command Line Tools are required. Run: xcode-select --install" >&2
    exit 1
fi
export CLANG_MODULE_CACHE_PATH="$task_root/.build/ModuleCache"
export SWIFTPM_MODULECACHE_OVERRIDE="$task_root/.build/ModuleCache"
task_build_flags=(-c release --disable-sandbox --cache-path "$task_root/.build/cache" --config-path "$task_root/.build/config" --security-path "$task_root/.build/security" --manifest-cache local)
if [ "$task_universal" = true ]; then
    task_binaries=()
    for task_arch in arm64 x86_64; do
        swift build "${task_build_flags[@]}" --scratch-path "$task_root/.build/universal/$task_arch" --triple "$task_arch-apple-macosx13.0"
        task_binary_path="$(swift build "${task_build_flags[@]}" --scratch-path "$task_root/.build/universal/$task_arch" --triple "$task_arch-apple-macosx13.0" --show-bin-path)"
        task_binaries+=("$task_binary_path/HyperSpace")
    done
else
    swift build "${task_build_flags[@]}"
    task_binary_path="$(swift build "${task_build_flags[@]}" --show-bin-path)"
fi
if [ ! -f "$task_root/Resources/AppIcon.icns" ]; then
    swift -module-cache-path "$task_root/.build/ModuleCache" "$task_root/scripts/make-icon.swift" "$task_root"
    /usr/bin/iconutil -c icns "$task_root/.build/AppIcon.iconset" -o "$task_root/Resources/AppIcon.icns"
fi
task_staging="$(mktemp -d "$task_root/.build/package.XXXXXX")"
trap 'rm -rf "$task_staging"' EXIT
task_app="$task_staging/HyperSpace.app"
mkdir -p "$task_app/Contents/MacOS" "$task_app/Contents/Resources"
if [ "$task_universal" = true ]; then
    /usr/bin/lipo -create "${task_binaries[@]}" -output "$task_app/Contents/MacOS/HyperSpace"
    for task_arch in arm64 x86_64; do
        /usr/bin/lipo "$task_app/Contents/MacOS/HyperSpace" -verify_arch "$task_arch"
    done
else
    cp "$task_binary_path/HyperSpace" "$task_app/Contents/MacOS/HyperSpace"
fi
cp "$task_root/Resources/Info.plist" "$task_app/Contents/Info.plist"
if [ -f "$task_root/Resources/AppIcon.icns" ]; then
    cp "$task_root/Resources/AppIcon.icns" "$task_app/Contents/Resources/AppIcon.icns"
fi
bash "$task_root/scripts/sign-app.sh" "$task_app"
task_output="$task_root/dist/HyperSpace.app"
mkdir -p "$task_root/dist"
if [ -e "$task_output" ]; then mv "$task_output" "$task_staging/previous.app"; fi
if ! mv "$task_app" "$task_output"; then
    if [ -e "$task_staging/previous.app" ]; then mv "$task_staging/previous.app" "$task_output"; fi
    exit 1
fi
echo "Built: $task_output"
du -sh "$task_output"
