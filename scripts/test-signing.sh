#!/bin/bash
set -euo pipefail
task_root="$(cd "$(dirname "$0")/.." && pwd)"
task_test="$(mktemp -d "$task_root/.build/signing-test.XXXXXX")"
trap 'rm -rf "$task_test"' EXIT

# Use different executable code, not just two signatures of the same binary.
for task_variant in 0 1; do
    task_app="$task_test/build-$task_variant.app"
    mkdir -p "$task_app/Contents/MacOS"
    printf 'int main(void) { return %s; }\n' "$task_variant" > "$task_test/main.c"
    /usr/bin/xcrun clang "$task_test/main.c" -o "$task_app/Contents/MacOS/HyperSpace"
    /bin/cp "$task_root/Resources/Info.plist" "$task_app/Contents/Info.plist"
    bash "$task_root/scripts/sign-app.sh" "$task_app"
    /usr/bin/codesign -d -r- "$task_app" 2>/dev/null > "$task_test/requirements-$task_variant.txt"
    /usr/bin/codesign -d --verbose=4 "$task_app" 2>&1 | /usr/bin/sed -n 's/^CDHash=//p' > "$task_test/hash-$task_variant.txt"
done

cmp "$task_test/requirements-0.txt" "$task_test/requirements-1.txt"
if cmp -s "$task_test/hash-0.txt" "$task_test/hash-1.txt"; then
    echo "Test fixtures unexpectedly have the same code hash." >&2
    exit 1
fi
task_requirement="$(/usr/bin/sed 's/^designated => //' "$task_test/requirements-0.txt")"
/usr/bin/codesign --verify --strict -R "=$task_requirement" "$task_test/build-1.app"

# Matching the bundle identifier without the certificate must not be sufficient.
/usr/bin/codesign --force --sign - --identifier local.hyperspace.mac "$task_test/build-1.app" 2>/dev/null
if /usr/bin/codesign --verify --strict -R "=$task_requirement" "$task_test/build-1.app" 2>/dev/null; then
    echo "An unrelated signature satisfied HyperSpace's designated requirement." >&2
    exit 1
fi
echo "PASS: changed executables retain the same certificate identity; unrelated signatures are rejected."
