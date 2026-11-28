#!/bin/bash
set -euo pipefail
task_root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$task_root"
export CLANG_MODULE_CACHE_PATH="$task_root/.build/ModuleCache"
export SWIFTPM_MODULECACHE_OVERRIDE="$task_root/.build/ModuleCache"
task_developer="$(xcode-select -p)"
task_macro_flags=()
if [ -f "$task_developer/usr/lib/swift/host/plugins/testing/libTestingMacros.dylib" ]; then
    task_macro_flags=(-Xswiftc -load-plugin-library -Xswiftc "$task_developer/usr/lib/swift/host/plugins/testing/libTestingMacros.dylib")
fi
swift test --disable-xctest --enable-swift-testing --disable-sandbox --cache-path "$task_root/.build/cache" --config-path "$task_root/.build/config" --security-path "$task_root/.build/security" --manifest-cache local -Xswiftc -F -Xswiftc "$task_developer/Library/Developer/Frameworks" -Xlinker -rpath -Xlinker "$task_developer/Library/Developer/Frameworks" "${task_macro_flags[@]}"
