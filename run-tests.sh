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

# Like run_redact, but feeds $1 on stdin instead of /dev/null.
run_redact_stdin() {
    local input="$1"; shift
    printf '%s' "$input" | "$CRUSH_RUN" run -L "$TEXT_SRC" --fs --fs-root "$ROOT" --max-steps 50000000 "$ROOT/src/redact.crush" -- "$@"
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

run_redact --words tests/fixtures/words.txt tests/fixtures/names.txt > /tmp/redact-out.txt
diff /tmp/redact-out.txt "$ROOT/tests/fixtures/names.expected" \
    || fail "--words output differs from expected"
echo "OK: --words masks whole words from the list"

if run_redact --words tests/fixtures/nope.txt tests/fixtures/clean.txt > /tmp/redact-out.txt 2>&1; then
    fail "missing word list must exit 1"
fi
grep -qF "no such word list" /tmp/redact-out.txt || fail "missing word list must say so"
echo "OK: missing word list exits 1"

if run_redact --words > /tmp/redact-out.txt 2>&1; then
    fail "--words with no file must exit 1"
fi
grep -qF -- "--words needs a file" /tmp/redact-out.txt || fail "--words with no file must say so"
echo "OK: --words with no file exits 1"

if run_redact --check tests/fixtures/check-clean.txt > /tmp/redact-out.txt 2>&1; then
    echo "OK: --check on clean input exits 0"
else
    fail "--check on clean input must exit 0"
fi
grep -qF "redact --check: clean" /tmp/redact-out.txt || fail "--check clean must say so"

run_redact --check tests/fixtures/check-dirty.txt > /tmp/redact-out.txt 2>&1 \
    && fail "--check on dirty input must exit 1"
diff /tmp/redact-out.txt "$ROOT/tests/fixtures/check-dirty.expected" \
    || fail "--check report differs from expected"
echo "OK: --check on dirty input exits 1 with the per-hit report"

run_redact --check --words tests/fixtures/words.txt tests/fixtures/check-words.txt > /tmp/redact-out.txt 2>&1 \
    && fail "--check --words on dirty input must exit 1"
diff /tmp/redact-out.txt "$ROOT/tests/fixtures/check-words.expected" \
    || fail "--check --words report differs from expected"
echo "OK: --check --words exits 1 with the per-hit report"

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

if run_redact --nope > /tmp/redact-out.txt 2>&1; then
    fail "unknown option must exit 1"
fi
grep -qF "unknown option" /tmp/redact-out.txt || fail "unknown option must say so"
echo "OK: unknown option exits 1"

echo ""
echo "=== 3b. stdin tests (piped input) ==="
run_redact_stdin 'contact alice@example.com
clean line
' - > /tmp/redact-out.txt
printf 'contact [REDACTED]\nclean line\n' > /tmp/redact-expected.txt
diff /tmp/redact-out.txt /tmp/redact-expected.txt \
    || fail "stdin with - must redact exactly"
echo "OK: stdin with - redacts exactly"

run_redact_stdin 'contact alice@example.com
clean line
' > /tmp/redact-out.txt
diff /tmp/redact-out.txt /tmp/redact-expected.txt \
    || fail "stdin with no file arg must redact exactly"
echo "OK: stdin with no file arg redacts exactly"

run_redact_stdin 'the falcon flies
' --words tests/fixtures/words.txt - > /tmp/redact-out.txt
printf 'the [REDACTED] flies\n' > /tmp/redact-expected.txt
diff /tmp/redact-out.txt /tmp/redact-expected.txt \
    || fail "stdin with --words must redact exactly"
echo "OK: stdin with --words redacts exactly"

run_redact_stdin 'contact alice@example.com
' --check - > /tmp/redact-out.txt 2>&1 \
    && fail "--check on dirty stdin must exit 1"
grep -qF "line 1: contact [REDACTED]" /tmp/redact-out.txt \
    || fail "--check on dirty stdin must report line 1"
echo "OK: --check on dirty stdin exits 1 with the report"

run_redact_stdin 'clean line
' --check > /tmp/redact-out.txt 2>&1 \
    || fail "--check on clean stdin must exit 0"
grep -qF "redact --check: clean" /tmp/redact-out.txt \
    || fail "--check on clean stdin must say so"
echo "OK: --check on clean stdin exits 0"

run_redact_stdin '' > /tmp/redact-out.txt
test ! -s /tmp/redact-out.txt || fail "empty stdin must print nothing"
echo "OK: empty stdin prints nothing"

echo ""
echo "=== 4. crush-pkg check ==="
(cd "$ROOT" && "$CRUSH_PKG" check)

echo ""
echo "ALL REDACT CHECKS PASSED."
