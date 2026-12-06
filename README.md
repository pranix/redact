# redact

Print text to stdout with secret shapes replaced by
`[REDACTED]`. A small Crush CLI on the text-crush regex engine.
Input is a file, or stdin (`-`, or no file argument at all).

```sh
redact secrets.txt
cat secrets.txt | redact -
redact --words names.txt report.md
redact --check ci-notes.txt && echo clean
```

## Patterns

Applied in order, specific before general:

- `-----BEGIN ... PRIVATE KEY-----` blocks — the whole block (header,
  body, footer) becomes one `[REDACTED]` line. Line-based, not regex.
- Assignments — `password|secret|token|api_key|api-key = "value"` (or
  `key: "value"`): the value is redacted, the key and separator are
  kept. `password = "hunter2"` → `password = "[REDACTED]"`.
- Bearer tokens — `Bearer <token>` (also covers
  `Authorization: Bearer <token>`: the header name stays, the token
  is redacted).
- GitHub tokens — `ghp_...`, `github_pat_...`.
- AWS access keys — `AKIA...`.
- Email addresses.
- Whole words from `--words` — see below.
- Long hex strings — runs of 32 or more hex chars (a 31-char run is
  untouched).

## Word list (`--words <file>`)

A newline-separated list of private names/words to mask in addition
to the built-in shapes. Blank lines and lines starting with `#` are
ignored; other lines are trimmed.

Matching rule: **whole words only**. A word is a maximal run of
`[A-Za-z0-9_]`; only a whole word equal to a list entry is masked.
Substrings never match — `malice` is untouched by `alice`, and
`alice2` is untouched — while adjacent repeats both match
(`falcon falcon` → `[REDACTED] [REDACTED]`). Matching is
case-sensitive. A list entry that is not a single word (it contains
a space or punctuation) can never equal a token, so it never
matches.

```sh
$ cat names.txt
falcon
# private project names
vstar

$ redact --words names.txt notes.txt
the [REDACTED] project ships soon
```

## Check mode (`--check`)

For CI (this is what `vstar guard`, the no-private-names check,
uses): do not print redacted output. Instead, print a short
per-hit report and exit 1 if anything would be masked, exit 0 if
the input is clean.

```sh
$ redact --check notes.txt; echo "exit: $?"
line 1: contact [REDACTED]
line 3: token [REDACTED]
redact --check: 2 hit(s) would be masked
exit: 1

$ redact --check clean.txt; echo "exit: $?"
redact --check: clean
exit: 0
```

Each hit is `line <n>: <the line as it would be redacted>`. A
private-key block is reported as `pem: private-key block would be
masked` (blocks span lines, so they are not attributed to one
line). The summary counts reported hits (masked lines, plus one
for a PEM block).

## Stdin

`redact -` and bare `redact` (no file argument) read stdin.
`io.read_line()` reads one line at a time and returns null on EOF
— verified live on crush-run 0.13.0, where it is ambient (no
grant). The local-crush skill's "no stdin / `io.read` not in the
runtime" note is stale: both `io.read` and `io.read_line` work in
0.13.0.

## Capabilities

`redact` needs exactly `--fs: fs.exists, fs.read` (see `crush-run caps`).
`io.print` and `io.read_line` are ambient. No network, no other
grants. Note: errors print to stdout — 0.13.0 has no stderr print —
so the non-zero exit is what marks a failure.

## Limits

- Matching is case-sensitive (lowercase keys only): `PASSWORD = "..."`
  is not redacted.
- Assignment values must be double-quoted: unquoted values
  (`password = hunter2`) are untouched.
- An unclosed private-key block drops the rest of the file
  (fail-closed). `-----BEGIN CERTIFICATE-----` blocks are not secrets
  and pass through.
- The hex rule is shape-only: any 32+ hex run is redacted, even a
  non-secret one (e.g. a long hash in a log line).
- Word-list entries are single words: a multi-word entry never
  matches. Hyphens and dots split words (`alice-x` masks `alice`
  if `alice` is listed).
- `--check`'s per-line report is line-scoped: a secret spanning
  lines (e.g. a quoted assignment value split across two lines)
  still fails the check, but is not attributed to a line.
- v1 change: bare `redact` with no arguments used to error with
  `missing <file>`; it now reads stdin, like `redact -`.

## Tests

```sh
./run-tests.sh
```

Four stages: capability audit, crush-test suite (11 groups; the
stdin test runs with stdin as `/dev/null`), CLI fixture tests
(exact stdout via diff, including `--words`, `--check` exit 0/1,
and piped-stdin cases), `crush-pkg check`.

## Examples

Mask a file, check a file for CI, mask stdin with a word list:

```sh
redact secrets.txt
redact --check notes.txt || echo "secrets found"
cat draft.md | redact --words names.txt -
```

## Publish

Not published yet. When it is: public repo + tag, then a PR to
`nixpt/capsules` adding `packages/redact.toml` (category `cli`).
