#!/usr/bin/env bash
# Tests the Makefile's Stellar CLI version guard with a stub binary.
set -euo pipefail

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
TMPDIR=$(mktemp -d)
STELLAR="$TMPDIR/stellar"
# The pin is read from the Makefile, so bumping it there is the whole change.
PIN=$(awk -F ':= *' '/^STELLAR_CLI_VERSION :=/ { print $2; exit }' "$ROOT/Makefile")
[ -n "$PIN" ] || { echo "FAIL: no STELLAR_CLI_VERSION in the Makefile" >&2; exit 1; }

cleanup() {
    rm -rf "$TMPDIR"
}
trap cleanup EXIT

cat >"$STELLAR" <<'STUB'
#!/usr/bin/env bash
if [ "${STELLAR_VERSION:-}" = "missing" ]; then
    exit 1
fi
printf 'stellar %s\n' "${STELLAR_VERSION:-}"
STUB
chmod +x "$STELLAR"

fail() {
    echo "FAIL: $1" >&2
    printf '%s\n' "$OUTPUT" >&2
    exit 1
}

run_rejected() {
    local target="$1"
    local version="$2"
    OUTPUT=""
    if OUTPUT=$(env STELLAR_VERSION="$version" PATH="$TMPDIR:$PATH" \
        make -s --no-print-directory -C "$ROOT" "$target" 2>&1); then
        fail "$target accepted stellar $version"
    fi
    [[ "$OUTPUT" == *"expected stellar CLI $PIN"* ]] ||
        fail "$target did not report the expected CLI version"
    [[ "$OUTPUT" == *"Install stellar CLI $PIN and retry."* ]] ||
        fail "$target did not provide an install instruction"
}

OUTPUT=$(env STELLAR_VERSION="$PIN" PATH="$TMPDIR:$PATH" \
    make -s --no-print-directory -C "$ROOT" check-stellar-cli-version 2>&1) ||
    fail "check rejected the pinned version"

for target in check-stellar-cli-version contract-build build-contract deploy-testnet attest read; do
    run_rejected "$target" 28.1.0
done

# A version that merely contains the pin as a substring is not the pin.
run_rejected check-stellar-cli-version "1$PIN"
run_rejected check-stellar-cli-version missing

printf '%s\n' "test-stellar-cli-version: all checks passed"
