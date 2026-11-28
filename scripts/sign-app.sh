#!/bin/bash
set -euo pipefail
umask 077
task_root="$(cd "$(dirname "$0")/.." && pwd)"
task_app="${1:?Usage: sign-app.sh path/to/HyperSpace.app}"

# A supplied Developer ID takes precedence. Ad-hoc signing must be explicit;
# never silently replace the persistent local identity after a signing failure.
if [ -n "${HYPERSPACE_SIGN_IDENTITY:-}" ]; then
    if [ "$HYPERSPACE_SIGN_IDENTITY" = "-" ]; then
        echo "Warning: explicit ad-hoc signing; changed builds require renewed macOS permissions." >&2
    fi
    /usr/bin/codesign --force --sign "$HYPERSPACE_SIGN_IDENTITY" --identifier local.hyperspace.mac "$task_app"
    /usr/bin/codesign --verify --strict "$task_app"
    exit 0
fi

task_signing="$task_root/.local-signing"
task_keychain="$task_signing/HyperSpace.keychain-db"
task_password_file="$task_signing/keychain-password"
task_certificate="$task_signing/certificate.pem"
task_fingerprint_file="$task_signing/certificate.sha1"
task_setup=""
task_cleanup() {
    task_status=$?
    if [ -f "$task_keychain" ]; then
        if ! /usr/bin/security lock-keychain "$task_keychain"; then task_status=1; fi
    fi
    if [ -n "$task_setup" ]; then rm -rf "$task_setup"; fi
    return "$task_status"
}
trap task_cleanup EXIT

if [ ! -e "$task_signing" ]; then
    mkdir -m 700 "$task_signing"
    task_setup="$(mktemp -d "$task_signing/setup.XXXXXX")"
    /usr/bin/openssl rand -base64 48 > "$task_password_file"
    cat > "$task_setup/certificate.cnf" <<'EOF'
[req]
prompt = no
distinguished_name = name
x509_extensions = codesigning
[name]
CN = HyperSpace Local Development
[codesigning]
basicConstraints = critical,CA:false
keyUsage = critical,digitalSignature
extendedKeyUsage = critical,codeSigning
subjectKeyIdentifier = hash
EOF
    /usr/bin/openssl req -new -newkey rsa:3072 -x509 -sha256 -days 7300 -nodes \
        -config "$task_setup/certificate.cnf" -keyout "$task_setup/private-key.pem" \
        -out "$task_certificate" > "$task_setup/generation.log" 2>&1
    /usr/bin/openssl pkcs12 -export -inkey "$task_setup/private-key.pem" -in "$task_certificate" \
        -out "$task_setup/identity.p12" -passout "file:$task_password_file"
    task_password="$(cat "$task_password_file")"
    /usr/bin/security create-keychain -p "$task_password" "$task_keychain"
    /usr/bin/security import "$task_setup/identity.p12" -k "$task_keychain" -P "$task_password" \
        -x -T /usr/bin/codesign > /dev/null
    /usr/bin/security set-key-partition-list -S apple-tool:,apple: -s -k "$task_password" "$task_keychain" > /dev/null
    /usr/bin/openssl x509 -in "$task_certificate" -noout -fingerprint -sha1 \
        | /usr/bin/sed 's/.*=//; s/://g' > "$task_fingerprint_file"
    echo "Created persistent HyperSpace signing identity in .local-signing."
    # Deliberately do not add this certificate to any trust store.
fi

for task_file in "$task_keychain" "$task_password_file" "$task_certificate" "$task_fingerprint_file"; do
    if [ ! -f "$task_file" ]; then
        echo "Local signing setup is incomplete: $task_file" >&2
        echo "Restore .local-signing from backup; signing will not silently create a different identity." >&2
        exit 1
    fi
done
task_fingerprint="$(cat "$task_fingerprint_file")"
if [[ ! "$task_fingerprint" =~ ^[0-9A-Fa-f]{40}$ ]]; then
    echo "Invalid local signing certificate fingerprint." >&2
    exit 1
fi
task_actual_fingerprint="$(/usr/bin/openssl x509 -in "$task_certificate" -noout -fingerprint -sha1 | /usr/bin/sed 's/.*=//; s/://g')"
if [ "$task_fingerprint" != "$task_actual_fingerprint" ]; then
    echo "The local signing certificate changed; refusing to replace HyperSpace's identity." >&2
    exit 1
fi

task_password="$(cat "$task_password_file")"
/usr/bin/security unlock-keychain -p "$task_password" "$task_keychain"
task_requirement="identifier \"local.hyperspace.mac\" and certificate leaf = H\"$task_fingerprint\""
/usr/bin/codesign --force --sign "$task_fingerprint" --keychain "$task_keychain" \
    --identifier local.hyperspace.mac --timestamp=none \
    --requirements "=designated => $task_requirement" "$task_app"
/usr/bin/codesign --verify --strict -R "=$task_requirement" "$task_app"
echo "Signed with the persistent HyperSpace certificate."
