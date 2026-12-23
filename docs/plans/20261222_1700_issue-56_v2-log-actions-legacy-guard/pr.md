# feat: v2 log actions + legacy landmine guard (#56)

Implements `docs/issues/56.md`; sub-plans and recorded design decisions in
`docs/plans/20261222_1700_issue-56_v2-log-actions-legacy-guard/`.

## Summary

Upstream vipo-go (4sp1/vipo-go @ `019d4321`) extended `/v1/logs` action
codes for v2: numeric session-lifecycle codes 16–21
(`ActionSessionStarted` … `ActionSessionAnnounced`) are now emitted
server-side, while the legacy 7–15 band contains a pre-v2 `new_note`
landmine that only exists in historical data. The Flutter client could
not handle any of this: the generated dart-dio decoder types `action`
as a six-value string enum and throws on numeric values, so fetching
history with v2 or landmine entries crashes.

This PR makes the client tolerant of that surface without touching the
generated code: the domain `LogAction` gains the six v2 session values
plus an `unknown` label, wire decoding is hand-written to accept legacy
strings, numeric 1–6, v2 16–21, and label 7–15 (never throw on them),
`POST /v1/logs` creation stays legacy-six-only mirroring upstream
`LogActionFromDomain`, and `LogsBloc` partitions the `LogAction.unknown` band out of rendered
history while recording it in state (`excluded`).

## Design decision (recorded in `docs/issues/56.md`)

Legacy action 7 (and the whole 7–15 band, plus any unparseable wire
action) is **labeled** `LogAction.unknown` with the literal wire text
kept on `LogEntry.rawAction`, never skipped or thrown at the mapper,
service, or repository layer; only `LogsBloc`'s render-time partition
excludes it from displayed history. Skipped entries are exclusively the
ones with unusable `id`/`session`/`timestamp`.

## Changes

- `lib/domain/models/log_action.dart`: adds `sessionStarted`,
  `sessionPaused`, `sessionResumed`, `sessionStopped`,
  `sessionCancelled`, `sessionAnnounced`, `unknown` after the legacy six.
- `lib/domain/models/log_entry.dart`: optional `rawAction` field carries
  the literal wire text (e.g. `'7'`) for labeled entries; equality/hash
  updated. Manual equality preserved (not equatable), matching
  `FactTuple`.
- `lib/domain/mappers/log_entry_mapper.dart` (hand-authored, generated
  client untouched):
  - `logActionFromWire`: tolerant decode — legacy strings, numeric
    1–6, v2 16–21; anything else (incl. the 7–15 landmine band) labels
    `LogAction.unknown`.
  - `wireCodeOf`: numeric code back; `unknown` has none.
  - `toCreateLogEntryRequest` hardening: v2 session values and
    `unknown` throw `ArgumentError` (upstream
    `LogActionFromDomain` rejects them; the server records v2 truth
    changes itself).
  - `logEntryFromRawMap`: one raw `/v1/logs` JSON entry map → domain
    `LogEntry`; `FormatException` only for unusable `id`/`session`/
    `timestamp` — a landmine action alone never throws.
- `lib/data/services/logs_service.dart`: `getLogs` no longer uses the
  generated `listLogEntries` (typed decode throws on numeric actions);
  it fetches `GET /v1/logs` plain-text via a constructor-injected
  `Dio` (`limit = 50`, `offset = 0` defaults preserved) and decodes via
`logEntryFromRawMap`, skipping malformed entries (unusable
  `id`/`session`/`timestamp` only; a landmine action alone is never
  skipped). `createLog` keeps
  the generated client. `DioException` propagates untouched.
- `lib/di.dart`: `LogsService` now receives the existing `Dio`.
- `lib/blocs/logs/`: `LogsLoadSuccess` gains an `excluded` list;
  `LogsBloc._partition` moves `LogAction.unknown` entries out of
  rendered `entries` but records them (skip-with-record, not
  exception). `LogCreated` emissions preserve prior exclusions.

## Tests

- New: `log_action_test.dart` (13-value vocab), `log_entry_model_test`
  (`rawAction` semantics), `log_action_wire_test.dart` (all wire forms,
  never-throws sweep, `wireCodeOf` round-trips, create guard),
  `log_entry_wire_test.dart` (raw entry decode, landmine 7 labeled,
  numeric session codes, `FormatException` cases),
  `logs_service_test.dart` raw-listing group (decode + skip, landmine
  labeled, empty body, `DioException` propagation),
  `logs_repository_test.dart` label pass-through group,
  `logs_bloc_test.dart` exclusion + exclusion-preservation across
  `LogCreated`.
- Existing mapper round-trip tests narrowed to the six creatable
  actions (v2/unknown now encode-guarded) — see `deviations.md`.

## Verification

`flutter analyze` clean ("No issues found"); `flutter test` all 155
tests pass, no live HTTP. Verified `listLogEntries` appears only under
generated `lib/data/api/`. Plan acceptance criteria
(v2 round-trips, landmine 7 labeled at every layer,
service/repository coverage on `GET /v1/logs`) each map to named test
files — see sub-plan 02 Task 3.

`docs/issues/56.md` now records the landmine design decision and has
its three acceptance-criteria checkboxes ticked with the named test
files (this commit).

## Deliberately open

- `LogsScreen`-visible history still renders from `entries` only; the
  `excluded` list is recorded but not displayed anywhere (per plan:
  recorded, not surfaced).
- Commit granularity deviates slightly from the plan (the
  `_toApiLogAction` sealed switch landed with the enum commit because
  exhaustiveness forced it) — see `deviations.md`.
