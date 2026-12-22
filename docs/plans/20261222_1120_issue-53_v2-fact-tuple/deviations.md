# Deviations — v2 fact tuple adoption (#53)

While executing `00-index.md` / `01-spec-vendor.md` / `02-fact-tuple.md`:

- **Spec fetch fallback used differently than planned.** The GitHub raw
  URL for commit `019d4321` returned 404 and the vipo-go workspace has no
  git backend (`jj` without colocated git), so `git show` also failed.
  The local vipo-go working copy (`/swarm/vipo-go/dev/openapi.json`) was
  sitting at exactly the pinned commit (`jj status` showed `@ = 019d4321`),
  so its file was copied directly. Verified: version `2.0.0`, `TimerState`
  present.

- **Commits 2 and 3 merged.** Regeneration (`01` Task 2) and the domain
  models (`02` Task 1) interleaved in the same jj working copy (jj
  auto-snapshots on every command; the background generator finished
  after the model files were written). `jj split` is prohibited by
  core-commands, so both landed in the commit described as
  `feat(api): regenerate client from openapi 2.0.0`.

- **Generated required fields are non-nullable.** dart-dio emitted
  non-nullable `status`, `durationMs`, `pauses`, `serverTime`, and
  `TimerPauseInterval.pausedAt` (all `required: true`). The planned `!`
  null-asserts in the mapper were dropped, per the plan's own caveat.

- **Round-trip judged via `toJson()`.** The generated `TimerState.==`
  compares `pauses` by list identity, so a whole-object round-trip
  comparison can never pass on freshly mapped lists. The mapper tests
  compare `toJson()` maps instead; object equality still covers every
  scalar field plus per-interval equality of `TimerPauseInterval`.

- **No `timerApi` getter.** The plan expected a `timerApi` getter on
  `VipoApi`; this generator emits a factory method `getTimerApi()`
  instead. The smoke test (`exposes the v2 TimerApi`) asserts on that.

- **Unused-import cleanup in plan-provided tests.** Both copied test
  files imported modules the plan text never used
  (`package:flutter/foundation.dart`, and later `fact_tuple.dart` in the
  mapper test); removed to keep `flutter analyze` at `No issues found!`.
