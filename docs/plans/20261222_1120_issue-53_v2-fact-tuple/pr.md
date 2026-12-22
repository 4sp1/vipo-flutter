# feat: adopt v2 fact tuple in the Flutter client

Implements `docs/issues/53.md`; sub-plans in
`docs/plans/20261222_1120_issue-53_v2-fact-tuple/`.

## Summary

vipo-go's v2 made the server the time master: one shared pomodoro loop
whose truth is a fact tuple (`status`, `duration_ms`, pause intervals,
RFC3339 timestamps) served over `GET /v2/timer/state`, five
`/v2/timer/{start,pause,resume,stop,cancel}` commands, and an SSE
stream. The Flutter client until now knew nothing of that surface. This
PR brings the client up to the point where it can deserialize that
truth: the 2.0.0 OpenAPI snapshot is vendored wholesale (no hand
merges), the dart-dio client is regenerated so `TimerApi` and the
`TimerState`/`TimerStatus`/`TimerPauseInterval`/`TimerStartRequest`
family exist, and the domain layer gains its first server-owned model —
`FactTuple`, a value-equal mirror of the generated `TimerState` with a
five-phase `TimerStatus` enum — round-trip mapped and tested. No UI or
BLoC behavior changes yet; consumption of the tuple is a follow-up.

## Changes

- `tooling/openapi.json`: replaced wholesale with the pinned upstream
  snapshot (`4sp1/vipo-go @ 019d4321`, version 2.0.0). v1 schemas
  untouched are gone in favor of the full v2 surface.
- `lib/data/api/**`: regenerated via `tooling/generate_api.sh` — adds
  `timer_api.dart` (`getTimerState`, `startTimer`, `pauseTimer`,
  `resumeTimer`, `stopTimer`, `cancelTimer`) and the four v2 models;
  `VipoApi` exposes the family via a `getTimerApi()` factory method.
- `lib/domain/models/timer_status.dart` (new): domain `TimerStatus`
  enum — `idle`, `running`, `paused`, `overtime`, `overtimePaused`.
- `lib/domain/models/fact_tuple.dart` (new): `FactTuple` + open-closed
  `TimerPauseInterval`, value equality throughout (`listEquals` for the
  pause list) so stream snapshots can be deduped.
- `lib/domain/mappers/fact_tuple_mapper.dart` (new): two-way mapping of
  status, pause intervals, and the whole tuple. The generated required
  fields are non-nullable, so no null-asserts are needed; the mapper
  document-recorded the direct mapping.
- Tests: `fact_tuple_model_test.dart` (five phases, value equality,
  open vs closed intervals), `fact_tuple_mapper_test.dart` (every
  status pair both ways, full round-trips incl. open and closed
  pauses), and an api smoke test addition asserting `getTimerApi()`.
- `deviations.md` (new): plan deviations recorded (spec fetch fallback,
  merged regeneration/models commit, non-nullable generated fields,
  `toJson()` round-trip judging, `getTimerApi()` naming).

## Verification

`flutter analyze` clean; `flutter test` all 135 tests pass (no live
HTTP). The `#53` criterion that no `announced_duration` /
`announcedDuration` leaks into `lib/` or `test/` was checked by
inspection sweep.

## Deliberately open

- Nothing consumes the tuple yet: no BLoC, SSE stream wiring, or UI
  renders server truth; the fact-tuple plumbing is a prerequisite, not
  the feature. Consumption is the next PR in the #53 series.
- Commit granularity deviates slightly from the plan (regeneration and
  models share one commit because jj snapshotted them into the same
  working copy; `jj split` is disallowed in this workflow) — see
  `deviations.md`.
