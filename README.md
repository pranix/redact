# redact

Print a text file to stdout with secret shapes replaced by
`[REDACTED]`. A small Crush CLI on the text-crush regex engine.

```sh
redact secrets.txt
redact --help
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
- Long hex strings — runs of 32 or more hex chars (a 31-char run is
  untouched).

## Capabilities

`redact` needs exactly `--fs: fs.exists, fs.read` (see `crush-run caps`).
`io.print` is ambient. No network, no other grants. Note: errors print
to stdout — 0.13.0 has no stderr print — so the non-zero exit is what
marks a failure.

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

## Tests

```sh
./run-tests.sh
```

Four stages: capability audit, crush-test suite, CLI fixture tests
(exact stdout via diff), `crush-pkg check`.

## Publish

Not published yet. When it is: public repo + tag, then a PR to
`nixpt/capsules` adding `packages/redact.toml` (category `cli`).
