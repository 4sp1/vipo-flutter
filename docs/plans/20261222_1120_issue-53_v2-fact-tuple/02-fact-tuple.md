# 02 — FactTuple domain model & mapper

> **For agentic workers:** REQUIRED SUB-SKILL: Use supervised-plan-execution to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Add the server-owned fact-tuple to the domain layer: `TimerStatus` enum, `TimerPauseInterval` and `FactTuple` models, and the API↔domain mapper, round-trip tested over every status and nullability combination.

**Architecture:** Follows the existing model/mapper pattern (plain value classes + top-level mapping functions in `lib/domain/mappers/`, mirroring `pomodoro_state_mapper.dart`). The generated API types come from sub-plan 01's regeneration.

**Tech Stack:** Dart ^3.10.4, flutter_test, the generated `TimerState` family under `lib/data/api/src/model/`.

---

### Task 1: TimerStatus + FactTuple models

**Files:**
- Create: `lib/domain/models/timer_status.dart`
- Create: `lib/domain/models/fact_tuple.dart`
- Test: `test/domain/fact_tuple_model_test.dart`

- [ ] **Step 1: Write the failing test**

```dart
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/foundation.dart';
import 'package:vipo/domain/models/fact_tuple.dart';
import 'package:vipo/domain/models/timer_status.dart';

void main() {
  test('TimerStatus has exactly the five v2 phases', () {
    expect(TimerStatus.values.length, 5);
    expect(
      TimerStatus.values,
      containsAll([
        TimerStatus.idle,
        TimerStatus.running,
        TimerStatus.paused,
        TimerStatus.overtime,
        TimerStatus.overtimePaused,
      ]),
    );
  });

  test('FactTuple equality is value-based', () {
    final a = FactTuple(
      status: TimerStatus.paused,
      durationMs: 1200000,
      pauses: [TimerPauseInterval(pausedAt: DateTime.parse('2026-12-22T10:00:00Z'))],
      serverTime: DateTime.parse('2026-12-22T10:01:00Z'),
      startedAt: DateTime.parse('2026-12-22T09:40:00Z'),
      announcedEnd: DateTime.parse('2026-12-22T10:00:00Z'),
      lastChange: DateTime.parse('2026-12-22T10:00:00Z'),
    );
    final b = FactTuple(
      status: TimerStatus.paused,
      durationMs: 1200000,
      pauses: [TimerPauseInterval(pausedAt: DateTime.parse('2026-12-22T10:00:00Z'))],
      serverTime: DateTime.parse('2026-12-22T10:01:00Z'),
      startedAt: DateTime.parse('2026-12-22T09:40:00Z'),
      announcedEnd: DateTime.parse('2026-12-22T10:00:00Z'),
      lastChange: DateTime.parse('2026-12-22T10:00:00Z'),
    );
    expect(a, equals(b));

    final minimal = FactTuple(
      status: TimerStatus.paused,
      durationMs: 1200000,
      pauses: const [],
      serverTime: DateTime.parse('2026-12-22T10:01:00Z'),
    );
    expect(minimal.status, TimerStatus.paused);
  });

  test('pause intervals compare on both fields', () {
    final open = TimerPauseInterval(pausedAt: DateTime.parse('2026-12-22T10:00:00Z'));
    final closed = TimerPauseInterval(
      pausedAt: DateTime.parse('2026-12-22T10:00:00Z'),
      resumedAt: DateTime.parse('2026-12-22T10:02:00Z'),
    );
    expect(open, isNot(equals(closed)));
    expect(TimerPauseInterval(pausedAt: open.pausedAt, resumedAt: open.resumedAt), open);
  });
}
```

- [ ] **Step 2: Run test to verify it fails**

Run: `flutter test test/domain/fact_tuple_model_test.dart`
Expected: FAIL with "Error: Not found: 'package:vipo/domain/models/fact_tuple.dart'" (or `timer_status.dart`).

- [ ] **Step 3: Write the models**

`lib/domain/models/timer_status.dart`:

```dart
/// Server-owned phase status of the global v2 pomodoro loop.
enum TimerStatus {
  idle,
  running,
  paused,
  overtime,
  overtimePaused,
}
```

`lib/domain/models/fact_tuple.dart`:

```dart
import 'package:flutter/foundation.dart' show listEquals;

import 'timer_status.dart';

/// One open-closed pause interval inside a phase.
class TimerPauseInterval {
  const TimerPauseInterval({
    required this.pausedAt,
    this.resumedAt,
  });

  final DateTime pausedAt;
  final DateTime? resumedAt;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is TimerPauseInterval &&
          other.pausedAt == pausedAt &&
          other.resumedAt == resumedAt;

  @override
  int get hashCode => Object.hash(pausedAt, resumedAt);
}

/// Server-owned truth for the v2 timer, one per stream event / snapshot.
///
/// Mirrors the generated `TimerState`: only `duration_ms` + `pauses` are
/// guaranteed present, everything timey is RFC3339 UTC whole seconds.
class FactTuple {
  const FactTuple({
    required this.status,
    required this.durationMs,
    required this.pauses,
    required this.serverTime,
    this.startedAt,
    this.announcedEnd,
    this.lastChange,
  });

  final TimerStatus status;
  final int durationMs;
  final DateTime? startedAt;
  final DateTime? announcedEnd;
  final List<TimerPauseInterval> pauses;
  final DateTime? lastChange;
  final DateTime serverTime;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is FactTuple &&
          other.status == status &&
          other.durationMs == durationMs &&
          other.startedAt == startedAt &&
          other.announcedEnd == announcedEnd &&
          listEquals(other.pauses, pauses) &&
          other.lastChange == lastChange &&
          other.serverTime == serverTime;

  @override
  int get hashCode => Object.hash(status, durationMs, startedAt, announcedEnd,
      Object.hashAll(pauses), lastChange, serverTime);
}
```

- [ ] **Step 4: Run test to verify it passes**

Run: `flutter test test/domain/fact_tuple_model_test.dart`
Expected: PASS (3 tests).

- [ ] **Step 5: Commit with caveman-commit**

Message:

```
feat(domain): add TimerStatus + FactTuple models

Fact tuple mirrors the server TimerState; pauses are open-closed
intervals; equality is value-based for stream dedup.
```

1. `mktemp`
2. Read the temp file
3. Write the message
4. `jj describe --stdin < "/tmp/tmp.XXXXXX" && rm "/tmp/tmp.XXXXXX" && jj new`

### Task 2: FactTuple mapper

**Files:**
- Create: `lib/domain/mappers/fact_tuple_mapper.dart`
- Test: `test/domain/fact_tuple_mapper_test.dart`

- [ ] **Step 1: Write the failing test**

```dart
import 'package:flutter_test/flutter_test.dart';
import 'package:vipo/data/api/src/model/timer_pause_interval.dart' as api;
import 'package:vipo/data/api/src/model/timer_state.dart' as api;
import 'package:vipo/data/api/src/model/timer_status.dart' as api;
import 'package:vipo/domain/mappers/fact_tuple_mapper.dart';
import 'package:vipo/domain/models/fact_tuple.dart';
import 'package:vipo/domain/models/timer_status.dart';

void main() {
  test('status mapping covers every pair both directions', () {
    expect(toTimerStatus(api.TimerStatus.idle), TimerStatus.idle);
    expect(toTimerStatus(api.TimerStatus.running), TimerStatus.running);
    expect(toTimerStatus(api.TimerStatus.paused), TimerStatus.paused);
    expect(toTimerStatus(api.TimerStatus.overtime), TimerStatus.overtime);
    expect(
        toTimerStatus(api.TimerStatus.overtimePaused),
        TimerStatus.overtimePaused);

    expect(toApiTimerStatus(TimerStatus.idle), api.TimerStatus.idle);
    expect(toApiTimerStatus(TimerStatus.running), api.TimerStatus.running);
    expect(toApiTimerStatus(TimerStatus.paused), api.TimerStatus.paused);
    expect(toApiTimerStatus(TimerStatus.overtime), api.TimerStatus.overtime);
    expect(
        toApiTimerStatus(TimerStatus.overtimePaused),
        api.TimerStatus.overtimePaused);
  });

  test('round-trip preserves the whole tuple for every status', () {
    // idle: no started_at, no announced_end, no pauses (server_time stays).
    final idleState = api.TimerState(
      status: api.TimerStatus.idle,
      durationMs: 1200000,
      pauses: [],
      serverTime: DateTime.parse('2026-12-22T09:00:00Z'),
    );
    expect(toApiTimerState(toFactTuple(idleState)), idleState);

    // full running tuple with one open pause interval.
    final runningState = api.TimerState(
      status: api.TimerStatus.running,
      durationMs: 1200000,
      pauses: [
        api.TimerPauseInterval(
          pausedAt: DateTime.parse('2026-12-22T10:00:00Z'),
          resumedAt: null,
        ),
      ],
      serverTime: DateTime.parse('2026-12-22T10:01:00Z'),
      startedAt: DateTime.parse('2026-12-22T09:40:00Z'),
      announcedEnd: DateTime.parse('2026-12-22T10:00:00Z'),
      lastChange: DateTime.parse('2026-12-22T10:00:00Z'),
    );
    expect(toApiTimerState(toFactTuple(runningState)), runningState);
    expect(
      toFactTuple(runningState).pauses.first.resumedAt,
      isNull,
    );
  });

  test('closed pause interval survives the round-trip', () {
    final closed = api.TimerPauseInterval(
      pausedAt: DateTime.parse('2026-12-22T10:00:00Z'),
      resumedAt: DateTime.parse('2026-12-22T10:02:00Z'),
    );
    final state = api.TimerState(
      status: api.TimerStatus.overtimePaused,
      durationMs: 60000,
      pauses: [closed],
      serverTime: DateTime.parse('2026-12-22T10:03:00Z'),
      startedAt: DateTime.parse('2026-12-22T09:40:00Z'),
      lastChange: DateTime.parse('2026-12-22T10:02:00Z'),
    );
    final domain = toFactTuple(state);
    expect(domain.pauses.single.resumedAt, DateTime.parse('2026-12-22T10:02:00Z'));
    expect(toApiTimerState(domain), state);
  });
}
```

- [ ] **Step 2: Run test to verify it fails**

Run: `flutter test test/domain/fact_tuple_mapper_test.dart`
Expected: FAIL with loader error for `fact_tuple_mapper.dart`.

- [ ] **Step 3: Write the mapper**

`lib/domain/mappers/fact_tuple_mapper.dart`:

```dart
import 'package:vipo/data/api/src/model/timer_pause_interval.dart' as api;
import 'package:vipo/data/api/src/model/timer_state.dart' as api;
import 'package:vipo/data/api/src/model/timer_status.dart' as api;
import 'package:vipo/domain/models/fact_tuple.dart';
import 'package:vipo/domain/models/timer_status.dart';

/// Converts the generated API enum `TimerStatus` into the domain enum.
TimerStatus toTimerStatus(api.TimerStatus apiStatus) {
  switch (apiStatus) {
    case api.TimerStatus.idle:
      return TimerStatus.idle;
    case api.TimerStatus.running:
      return TimerStatus.running;
    case api.TimerStatus.paused:
      return TimerStatus.paused;
    case api.TimerStatus.overtime:
      return TimerStatus.overtime;
    case api.TimerStatus.overtimePaused:
      return TimerStatus.overtimePaused;
  }
}

/// Converts the domain `TimerStatus` back to the generated enum.
api.TimerStatus toApiTimerStatus(TimerStatus status) {
  switch (status) {
    case TimerStatus.idle:
      return api.TimerStatus.idle;
    case TimerStatus.running:
      return api.TimerStatus.running;
    case TimerStatus.paused:
      return api.TimerStatus.paused;
    case TimerStatus.overtime:
      return api.TimerStatus.overtime;
    case TimerStatus.overtimePaused:
      return api.TimerStatus.overtimePaused;
  }
}

TimerPauseInterval _toDomainPauseInterval(api.TimerPauseInterval apiInterval) {
  return TimerPauseInterval(
    pausedAt: apiInterval.pausedAt!,
    resumedAt: apiInterval.resumedAt,
  );
}

api.TimerPauseInterval _toApiPauseInterval(TimerPauseInterval interval) {
  return api.TimerPauseInterval(
    pausedAt: interval.pausedAt,
    resumedAt: interval.resumedAt,
  );
}

/// Converts the generated API `TimerState` into the domain `FactTuple`.
FactTuple toFactTuple(api.TimerState state) {
  return FactTuple(
    status: toTimerStatus(state.status),
    durationMs: state.durationMs!,
    pauses: state.pauses!.map(_toDomainPauseInterval).toList(),
    serverTime: state.serverTime!,
    startedAt: state.startedAt,
    announcedEnd: state.announcedEnd,
    lastChange: state.lastChange,
  );
}

/// Converts the domain `FactTuple` back into the generated `TimerState`.
api.TimerState toApiTimerState(FactTuple tuple) {
  return api.TimerState(
    status: toApiTimerStatus(tuple.status),
    durationMs: tuple.durationMs,
    pauses: tuple.pauses.map(_toApiPauseInterval).toList(),
    serverTime: tuple.serverTime,
    startedAt: tuple.startedAt,
    announcedEnd: tuple.announcedEnd,
    lastChange: tuple.lastChange,
  );
}
```

Caveat encoded by the `!`: the spec's `required` list gives us non-null `status`/`duration_ms`/`pauses`/`server_time`, but dart-dio's generated fields stay optional. Check the actual generated field declarations with `grep -n "pausedAt\|resumedAt\|durationMs" lib/data/api/src/model/timer_state.dart lib/data/api/src/model/timer_pause_interval.dart` and align the null-asserts/mapping exactly with what the generator produced (e.g. if `pausedAt` came out non-nullable `DateTime`, drop the `!` in `_toDomainPauseInterval`). If the generated `overtime_paused` variant is named differently than `overtimePaused`, rename the mapping cases accordingly and update both tests.

- [ ] **Step 4: Run test to verify it passes**

Run: `flutter test test/domain/fact_tuple_mapper_test.dart`
Expected: PASS (3 tests).

- [ ] **Step 5: Analyzer + full suite**

```bash
flutter analyze
flutter test
```

Expected: `No issues found!`, all green.

- [ ] **Step 6: Commit with caveman-commit**

Message:

```
feat(domain): map generated TimerState to FactTuple

Round-trip mapping over all five statuses, with required-field
null-asserts aligned to the generated surface; pauses preserve
their open/closed shape.
```

1. `mktemp`
2. Read the temp file
3. Write the message
4. `jj describe --stdin < "/tmp/tmp.XXXXXX" && rm "/tmp/tmp.XXXXXX" && jj new`

### Task 3: Client wiring smoke test + criterion sweep

**Files:**
- Modify: `test/data/api_smoke_test.dart` (or create if absent)
- Only-if-needed: `lib/data/api_client.dart`
- Criterion: no `announced_duration` leakage

- [ ] **Step 1: Confirm the smoke-test file state**

Read `test/data/api_smoke_test.dart` and `lib/data/api_client.dart` in full. `buildApiClient()` already returns a `VipoApi`, so no production change is expected unless the barrel needs re-export.

- [ ] **Step 2: Add the timer-getter assertion (failing first)**

```dart
    test('exposes the v2 TimerApi', () {
      expect(vipo.timerApi, isNotNull);
    });
```

Adjust `vipo` to the local variable name the existing file uses for its `VipoApi` instance. Run: `flutter test test/data/api_smoke_test.dart` — expected FAIL only if the getter name is missing/misnamed; if it fails, grep `lib/data/api/vipo_api.dart` for the real getter and rename the access accordingly before continuing.

- [ ] **Step 3: Verify the no-leak criterion from #53**

```bash
! grep -rq "announced_duration\|announcedDuration" lib/
```

Expected: command exits 0 (no leaked field anywhere under `lib/`). A hit means the generated models or a mapping kept the phantom field — root-cause it in the vendored spec/generator flags before proceeding.

- [ ] **Step 4: Full suite**

Run: `flutter test`
Expected: PASS (entire suite, no live HTTP).

- [ ] **Step 5: Commit with caveman-commit**

Message:

```
test(api): smoke-check TimerApi exposure in VipoApi

Guards the hypothetical client-leading v2-Apis-field regression;
also asserts no announced_duration leakage per #53.
```

1. `mktemp`
2. Read the temp file
3. Write the message
4. `jj describe --stdin < "/tmp/tmp.XXXXXX" && rm "/tmp/tmp.XXXXXX" && jj new`

Then tick the two `02-fact-tuple` boxes in `00-index.md` in a **separate commit** (core-commands sequence), message: `docs(plans): mark 02-fact-tuple done in v2-fact-tuple`.
