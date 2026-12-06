#!/usr/bin/env bash
# Runs the redact checks: capability audit, crush-test suite, CLI fixture
# tests (exact stdout via diff), crush-pkg check. Expects a crush 0.13.0
# toolchain (or set CRUSH_BIN), a text-crush checkout (or set TEXT_SRC),
# and a crush-test checkout (or set CRUSH_TEST_SRC).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
CRUSH_BIN="${CRUSH_BIN:-$HOME/workspace/crush-bin/crush-0.13.0-x86_64-unknown-linux-gnu}"
CRUSH_RUN="${CRUSH_RUN:-$CRUSH_BIN/crush-run}"
CRUSH_PKG="${CRUSH_PKG:-$CRUSH_BIN/crush-pkg}"
TEXT_SRC="${TEXT_SRC:-$HOME/workspace/text-crush/src}"
CRUSH_TEST_SRC="${CRUSH_TEST_SRC:-$HOME/workspace/crush-test/src}"

fail() { echo "FAIL: $*" >&2; exit 1; }

run_redact() {
    "$CRUSH_RUN" run -L "$TEXT_SRC" --fs --fs-root "$ROOT" --max-steps 50000000 "$ROOT/src/redact.crush" -- "$@" < /dev/null
}

echo "=== 1. Capability audit on src/redact.crush ==="
CAPS_OUT="$("$CRUSH_RUN" caps -L "$TEXT_SRC" "$ROOT/src/redact.crush")"
echo "$CAPS_OUT"
echo "$CAPS_OUT" | grep -qF -- "--fs: fs.exists, fs.read" \
    || fail "caps must list exactly fs.exists, fs.read"
echo "$CAPS_OUT" | grep -qF -- "--polyglot" \
    && fail "caps must not list polyglot"
echo "OK: redact needs only fs.exists, fs.read"

echo ""
echo "=== 2. Running tests/test_redact.crush (powered by crush-test) ==="
"$CRUSH_RUN" run -L "$ROOT/src" -L "$TEXT_SRC" -L "$CRUSH_TEST_SRC" --max-steps 50000000 "$ROOT/tests/test_redact.crush" < /dev/null

echo ""
echo "=== 3. CLI fixture tests (exact stdout) ==="
run_redact tests/fixtures/clean.txt > /tmp/redact-out.txt
diff /tmp/redact-out.txt "$ROOT/tests/fixtures/clean.expected" \
    || fail "clean.txt must pass through unchanged"
echo "OK: clean.txt unchanged"

run_redact tests/fixtures/secrets.txt > /tmp/redact-out.txt
diff /tmp/redact-out.txt "$ROOT/tests/fixtures/secrets.expected" \
    || fail "secrets.txt output differs from expected"
echo "OK: secrets.txt redacted exactly"

run_redact tests/fixtures/mixed.txt > /tmp/redact-out.txt
diff /tmp/redact-out.txt "$ROOT/tests/fixtures/mixed.expected" \
    || fail "mixed.txt output differs from expected"
echo "OK: mixed.txt redacted exactly"

if run_redact tests/fixtures/nope.txt > /tmp/redact-out.txt 2>&1; then
    fail "missing file must exit 1"
fi
grep -qF "no such file" /tmp/redact-out.txt || fail "missing file must say so"
echo "OK: missing file exits 1"

OUT="$(run_redact --help)"
echo "$OUT" | grep -qF "usage: redact" || fail "--help must print usage"
echo "OK: --help exits 0"

if run_redact tests/fixtures/clean.txt extra > /tmp/redact-out.txt 2>&1; then
    fail "too many arguments must exit 1"
fi
echo "OK: too many arguments exits 1"

echo ""
echo "=== 4. crush-pkg check ==="
(cd "$ROOT" && "$CRUSH_PKG" check)

echo ""
echo "ALL REDACT CHECKS PASSED."
