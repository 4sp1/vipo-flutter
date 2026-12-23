# Deviations — 20261222_1700_issue-56_v2-log-actions-legacy-guard

All deviations were forced by compile/analyze errors or test regressions the
plan's steps did not anticipate; none change the design.

## 01 Task 1 (LogAction v2 values + LogEntry.rawAction)

- **`_toApiLogAction` sealed-switch pulled forward into commit 1** instead of
  Task 2. Extending the domain enum in Task 1 makes the old six-case switch
  non-exhaustive (`flutter analyze` error), so Task 1's "full suite green"
  gate was unreachable without it. The thrown `ArgumentError` text is exactly
  the one Task 2 specified, so Task 2 became test-only (tests for the throw
  were still written / run there).
- **Legacy round-trip tests in `test/domain/log_entry_mapper_test.dart` were
  edited** (plan said "unaffected"). They iterated `LogAction.values`, which
  now includes v2/unknown that legitimately throw on encode. Narrowed both
  round-trips (`toApiLogEntry`, `toCreateLogEntryRequest`) to the six legacy
  actions and added a `toApiLogEntry` throw test looping
  `LogAction.values.skip(6)`.

## 01 Task 3 (logEntryFromRawMap)

- Import ordering fix in `log_entry_mapper.dart` during upstreaming of the
  new decoder (cosmetic; the plan's required
  `import 'package:vipo/domain/models/timer_mode.dart';` is present).

## 02 Task 1 (LogsService raw listing)

- **`registerFallbackValue<Options>(Options())` → `registerFallbackValue(Options())`**:
  the repo's pinned `mocktail 1.0.5` has a 0-type-parameter signature; the
  plan's snippet targets a newer mocktail.
- Dropped the plan's unused `api.LogAction` import in
  `test/domain/log_action_wire_test.dart` (analyzer keeps the suite at
  "No issues found"). Same for the unused `LogEntry` import in the plan's
  `log_entry_wire_test.dart` snippet.
- During the service-test rewrite two `edit` matches clipped unrelated test
  bodies (`createLog` propagation, repo `503` test); both were restored
  verbatim and are covered in the current suite.

## 02 Task 2 / Task 3

- None. `LogsLoadSuccess.excluded`, `_partition`, both bloc tests, and the
  final `listLogEntries`-only-in-generated-code check landed as written.
