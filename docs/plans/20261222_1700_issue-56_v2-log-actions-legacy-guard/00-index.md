# v2 log actions + legacy guard (#56) — Index

**Issue:** docs/issues/56.md

Sub-plans (execution order):

- [ ] 01-log-action-domain — extend domain `LogAction` with the six v2 session actions + `unknown`, add `LogEntry.rawAction`, and hand-write the tolerant wire decoders (`logActionFromWire`, `wireCodeOf`, `logEntryFromRawMap`)
- [ ] 02-wire-listing-and-guard — `LogsService.getLogs` switches to a raw, tolerant `GET /v1/logs` listing (injected `Dio`), and `LogsBloc` excludes the 7–15 landmine band from rendered history while recording it

Concurrent-eligible batches: none — `02` depends on `01`'s decoders and `LogEntry.rawAction`.

Why this order and split: `02` cannot compile before `01` exists (it calls `logEntryFromRawMap` and reads `LogAction.unknown`). Each sub-plan is its own reviewable unit; the domain work and the data/BLoC work stay separable.

## Recorded design decisions (issue 56's "design decision recorded here")

- Wire facts, cited by commit id `019d4321a57e7047c23b301f49744d5663854aae` (4sp1/vipo-go, contract `docs/client-contract.md` §3.4 and `internal/domain/state/log/entry.go`):
  - `/v1/logs` action codes: legacy `start..select` = 1–6, **value 7 = pre-v2 `new_note` landmine, 7–15 band MUST be excluded from history**, v2 = **16–21** (`ActionSessionStarted` … `ActionSessionAnnounced`).
  - Upstream `LogActionFromDomain` errors on unknown/v2 actions, so `POST /v1/logs` creation stays legacy-six-only; the server records v2 truth changes itself (no client tallying).
- Domain `LogAction` gains, after the six legacy values: `sessionStarted`, `sessionPaused`, `sessionResumed`, `sessionStopped`, `sessionCancelled`, `sessionAnnounced`, and `unknown` (landmine band + anything unparseable).
- Labeled, not exception: a 7–15 wire value decodes to `LogAction.unknown` with the literal wire text preserved on `LogEntry.rawAction` (e.g. `'7'`). Nothing throws on those entries.
- `LogsBloc` keeps rendering clean `entries` and records skips in `LogsLoadSuccess.excluded` (skip-with-record, not exception).
- Undecodable entries (bad `id`/`session`/`timestamp`) are `FormatException`d by the decoder and skipped by the listing path; a landmine *action* alone never produces a `FormatException`.
