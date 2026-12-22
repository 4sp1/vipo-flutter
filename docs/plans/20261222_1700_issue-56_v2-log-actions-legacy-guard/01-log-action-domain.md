# 01 — LogAction v2 values, LogEntry.rawAction, tolerant wire mapping

> **For agentic workers:** REQUIRED SUB-SKILL: Use supervised-plan-execution to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Extend the domain log-action vocabulary with the six v2 session lifecycle values plus an `unknown` label, preserve the raw wire value on `LogEntry`, and hand-write the wire decoder/encoder helpers that tolerate legacy numeric codes and the 7–15 landmine band without ever throwing for them.

**Architecture:** Pure domain-layer change. The generated API `LogAction` (`lib/data/api/src/model/log_action.dart`) stays a six-value string enum and is never touched. All tolerance lives in `lib/domain/mappers/log_entry_mapper.dart`, mirroring the upstream constants recorded in `00-index.md`. Domain model equality style follows `lib/domain/models/fact_tuple.dart` (manual `==` + `Object.hash`, not equatable).

**Tech Stack:** Dart ^3.10.4, flutter_test. No new dependencies.

---

### Task 1: LogAction v2 values + `LogEntry.rawAction`

**Files:**
- Modify: `lib/domain/models/log_action.dart`
- Modify: `lib/domain/models/log_entry.dart`
- Rewrite: `test/domain/log_action_test.dart`
- Modify: `test/domain/log_entry_model_test.dart`

- [ ] **Step 1: Rewrite the failing enum test**

Replace the entire content of `test/domain/log_action_test.dart` with:

```dart
import 'package:flutter_test/flutter_test.dart';
import 'package:vipo/domain/models/log_action.dart';

void main() {
  test('LogAction has the legacy six, then the v2 session values, then unknown',
      () {
    expect(LogAction.values.map((e) => e.name).toList(), [
      'start',
      'pause',
      'resume',
      'reset',
      'expire',
      'select',
      'sessionStarted',
      'sessionPaused',
      'sessionResumed',
      'sessionStopped',
      'sessionCancelled',
      'sessionAnnounced',
      'unknown',
    ]);
  });

  test('every value is distinct', () {
    final names = LogAction.values.map((e) => e.name).toSet();
    expect(names.length, LogAction.values.length);
  });
}
```

Note: the legacy six keep their current relative order (`start, pause, resume, reset, expire, select`) — the generated client and all existing round-trip tests depend on stable naming, not order, but preserving both avoids churn in `test/domain/log_entry_mapper_test.dart`.

- [ ] **Step 2: Run test to verify it fails**

Run: `flutter test test/domain/log_action_test.dart`
Expected: FAIL — the list has 7 names, expected 13.

- [ ] **Step 3: Add `LogEntry.rawAction` failing test**

In `test/domain/log_entry_model_test.dart`, append inside `main()` (after the last test, before the closing `}`):

```dart
  test('rawAction is optional, labels the raw wire value, and participates in equality',
      () {
    final withoutRaw = LogEntry(
      id: '1',
      pomodoroState: TimerMode.work,
      action: LogAction.start,
      createdAt: DateTime(2026, 12, 22),
    );
    final labeled = LogEntry(
      id: '1',
      pomodoroState: TimerMode.work,
      action: LogAction.unknown,
      createdAt: DateTime(2026, 12, 22),
      rawAction: '7',
    );

    expect(withoutRaw.rawAction, isNull);
    expect(labeled.rawAction, '7');

    final sameLabeled = LogEntry(
      id: '1',
      pomodoroState: TimerMode.work,
      action: LogAction.unknown,
      createdAt: DateTime(2026, 12, 22),
      rawAction: '7',
    );
    expect(labeled, equals(sameLabeled));
    expect(labeled, isNot(equals(withoutRaw)));
  });
```

(If the test file's imports do not already include `log_action.dart` and `timer_mode.dart`, add `import 'package:vipo/domain/models/log_action.dart';` and `import 'package:vipo/domain/models/timer_mode.dart';`.)

- [ ] **Step 4: Run test to verify it fails**

Run: `flutter test test/domain/log_entry_model_test.dart`
Expected: FAIL with `rawAction` not defined / extra positional argument errors.

- [ ] **Step 5: Implement the enum and the field**

Replace the entire content of `lib/domain/models/log_action.dart` with:

```dart
/// Domain mirror of the API's `LogAction` enum, extended for v2.
///
/// Kept free of any `lib/data/api/` import so the domain layer
/// never depends on generated code.
///
/// The six v2 `session*` values mirror upstream
/// 4sp1/vipo-go `internal/domain/state/log/entry.go` @ 019d4321
/// (`ActionSessionStarted` … `ActionSessionAnnounced`, wire codes 16–21).
/// `unknown` labels the 7–15 landmine band and any unparseable wire value;
/// the literal wire text is preserved on `LogEntry.rawAction`.
enum LogAction {
  start,
  pause,
  resume,
  reset,
  expire,
  select,
  sessionStarted,
  sessionPaused,
  sessionResumed,
  sessionStopped,
  sessionCancelled,
  sessionAnnounced,
  unknown,
}
```

In `lib/domain/models/log_entry.dart`, make exactly these edits:

- Add `rawAction` to the constructor after `createdAt`:

```dart
  const LogEntry({
    required this.id,
    required this.pomodoroState,
    required this.action,
    required this.createdAt,
    this.rawAction,
  });
```

- Add the field and doc line after the `createdAt` field declaration:

```dart
  final DateTime createdAt;

  /// Literal wire text of [action] when it came from a non-generated
  /// decode path, e.g. `'7'` for a landmine-band entry labeled
  /// `LogAction.unknown`. `null` for ordinary entries.
  final String? rawAction;
```

- Update equality, hash, and `toString` to:

```dart
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is LogEntry &&
          other.id == id &&
          other.pomodoroState == pomodoroState &&
          other.action == action &&
          other.createdAt == createdAt &&
          other.rawAction == rawAction;

  @override
  int get hashCode =>
      Object.hash(id, pomodoroState, action, createdAt, rawAction);

  @override
  String toString() =>
      'LogEntry(id: $id, pomodoroState: $pomodoroState, action: $action, '
      'createdAt: $createdAt, rawAction: $rawAction)';
```

- [ ] **Step 6: Run tests to verify they pass**

Run: `flutter test test/domain/log_action_test.dart test/domain/log_entry_model_test.dart`
Expected: PASS.

- [ ] **Step 7: Run the full suite — do not commit until green**

Run: `flutter analyze && flutter test`
Expected: analyze clean, suite green. If `flutter analyze` flags anything, fix it before proceeding.

- [ ] **Step 8: Commit with caveman-commit**

Message:

```
feat(domain): add v2 session log actions + rawAction labels

Upstream records v2 truth changes as action codes 16–21; the 7–15
band is a legacy landmine that must be labeled, never thrown on.
```

Commit sequence from `core-commands`:

1. `mktemp`
2. Read the temp file
3. Write the message
4. `jj describe --stdin < "/tmp/tmp.XXXXXX" && rm "/tmp/tmp.XXXXXX" && jj new`

### Task 2: `logActionFromWire` / `wireCodeOf` / create-only guard

**Files:**
- Modify: `lib/domain/mappers/log_entry_mapper.dart`
- Create: `test/domain/log_action_wire_test.dart`

- [ ] **Step 1: Write the failing wire-decode tests**

Create `test/domain/log_action_wire_test.dart` with:

```dart
import 'package:flutter_test/flutter_test.dart';
import 'package:vipo/domain/models/log_action.dart';
import 'package:vipo/domain/mappers/log_entry_mapper.dart';
import 'package:vipo/data/api/src/model/log_action.dart' as api;

void main() {
  group('logActionFromWire', () {
    test('maps the six string actions', () {
      expect(logActionFromWire('start'), LogAction.start);
      expect(logActionFromWire('pause'), LogAction.pause);
      expect(logActionFromWire('resume'), LogAction.resume);
      expect(logActionFromWire('reset'), LogAction.reset);
      expect(logActionFromWire('expire'), LogAction.expire);
      expect(logActionFromWire('select'), LogAction.select);
    });

    test('maps legacy numeric codes 1-6', () {
      expect(logActionFromWire(1), LogAction.start);
      expect(logActionFromWire(2), LogAction.pause);
      expect(logActionFromWire(3), LogAction.reset);
      expect(logActionFromWire(4), LogAction.expire);
      expect(logActionFromWire(5), LogAction.resume);
      expect(logActionFromWire(6), LogAction.select);
    });

    test('maps v2 session codes 16-21', () {
      expect(logActionFromWire(16), LogAction.sessionStarted);
      expect(logActionFromWire(17), LogAction.sessionPaused);
      expect(logActionFromWire(18), LogAction.sessionResumed);
      expect(logActionFromWire(19), LogAction.sessionStopped);
      expect(logActionFromWire(20), LogAction.sessionCancelled);
      expect(logActionFromWire(21), LogAction.sessionAnnounced);
    });

    test('labels the landmine band and unknown values, never throws', () {
      for (final code in [0, 7, 8, 9, 10, 11, 12, 13, 14, 15, 22, 99, -1]) {
        final value = logActionFromWire(code);
        expect(value, LogAction.unknown,
            reason: 'code $code should label unknown');
      }
      for (final junk in [null, 2.5, true, [], {}, 'new_note', 'stop']) {
        expect(logActionFromWire(junk), LogAction.unknown);
      }
    });
  });

  group('wireCodeOf', () {
    test('round-trips the legacy six', () {
      for (final a in [
        LogAction.start,
        LogAction.pause,
        LogAction.reset,
        LogAction.expire,
        LogAction.resume,
        LogAction.select
      ]) {
        expect(logActionFromWire(wireCodeOf(a)), a);
      }
    });

    test('round-trips every v2 session value', () {
      expect(wireCodeOf(LogAction.sessionStarted), 16);
      expect(wireCodeOf(LogAction.sessionPaused), 17);
      expect(wireCodeOf(LogAction.sessionResumed), 18);
      expect(wireCodeOf(LogAction.sessionStopped), 19);
      expect(wireCodeOf(LogAction.sessionCancelled), 20);
      expect(wireCodeOf(LogAction.sessionAnnounced), 21);
      for (final a in [
        LogAction.sessionStarted,
        LogAction.sessionPaused,
        LogAction.sessionResumed,
        LogAction.sessionStopped,
        LogAction.sessionCancelled,
        LogAction.sessionAnnounced,
      ]) {
        expect(logActionFromWire(wireCodeOf(a)), a);
      }
    });

    test('unknown has no wire code', () {
      expect(wireCodeOf(LogAction.unknown), isNull);
    });
  });

  group('toCreateLogEntryRequest rejects non-writable actions', () {
    test('throws ArgumentError for v2 session values and unknown', () {
      final entry = LogEntry(
        id: '1',
        pomodoroState: TimerMode.work,
        action: LogAction.sessionStopped,
        createdAt: DateTime(2026, 12, 22),
      );
      expect(() => toCreateLogEntryRequest(entry), throwsArgumentError);
    });
  });
}
```

- [ ] **Step 2: Run test to verify it fails**

Run: `flutter test test/domain/log_action_wire_test.dart`
Expected: FAIL — `logActionFromWire`, `wireCodeOf` undefined.

- [ ] **Step 3: Implement the helpers in `log_entry_mapper.dart`**

In `lib/domain/mappers/log_entry_mapper.dart`, add these public helpers above `_toDomainLogAction`:

```dart
/// UPSTREAM WIRE FACT (4sp1/vipo-go @ 019d4321,
/// internal/domain/state/log/entry.go):
/// numeric action codes — legacy start..select = 1..6, value 7 is the
/// pre-v2 `new_note` landmine (7..15 excluded band), v2 session
/// lifecycle = 16..21. Never hardcode an observed cadence beyond this.
LogAction logActionFromWire(Object? raw) {
  if (raw is String) {
    switch (raw) {
      case 'start':
        return LogAction.start;
      case 'pause':
        return LogAction.pause;
      case 'resume':
        return LogAction.resume;
      case 'reset':
        return LogAction.reset;
      case 'expire':
        return LogAction.expire;
      case 'select':
        return LogAction.select;
    }
  }
  final code = raw is int ? raw : int.tryParse(raw is String ? raw : '');
  if (code == null) {
    return LogAction.unknown;
  }
  switch (code) {
    case 1:
      return LogAction.start;
    case 2:
      return LogAction.pause;
    case 3:
      return LogAction.reset;
    case 4:
      return LogAction.expire;
    case 5:
      return LogAction.resume;
    case 6:
      return LogAction.select;
    case 16:
      return LogAction.sessionStarted;
    case 17:
      return LogAction.sessionPaused;
    case 18:
      return LogAction.sessionResumed;
    case 19:
      return LogAction.sessionStopped;
    case 20:
      return LogAction.sessionCancelled;
    case 21:
      return LogAction.sessionAnnounced;
    default:
      return LogAction.unknown;
  }
}

/// Numeric wire code for a [LogAction], or `null` when it has none
/// (`unknown`). v2 session values have codes but are not creatable
/// via POST /v1/logs — the server records them itself.
int? wireCodeOf(LogAction action) {
  switch (action) {
    case LogAction.start:
      return 1;
    case LogAction.pause:
      return 2;
    case LogAction.reset:
      return 3;
    case LogAction.expire:
      return 4;
    case LogAction.resume:
      return 5;
    case LogAction.select:
      return 6;
    case LogAction.sessionStarted:
      return 16;
    case LogAction.sessionPaused:
      return 17;
    case LogAction.sessionResumed:
      return 18;
    case LogAction.sessionStopped:
      return 19;
    case LogAction.sessionCancelled:
      return 20;
    case LogAction.sessionAnnounced:
      return 21;
    case LogAction.unknown:
      return null;
  }
}
```

Then harden `_toApiLogAction` — replace its body's six `return` cases plus every v2/unknown case with an explicit sealed switch:

```dart
api.LogAction _toApiLogAction(LogAction a) {
  switch (a) {
    case LogAction.start:
      return api.LogAction.start;
    case LogAction.pause:
      return api.LogAction.pause;
    case LogAction.resume:
      return api.LogAction.resume;
    case LogAction.reset:
      return api.LogAction.reset;
    case LogAction.expire:
      return api.LogAction.expire;
    case LogAction.select:
      return api.LogAction.select;
    case LogAction.sessionStarted:
    case LogAction.sessionPaused:
    case LogAction.sessionResumed:
    case LogAction.sessionStopped:
    case LogAction.sessionCancelled:
    case LogAction.sessionAnnounced:
    case LogAction.unknown:
      throw ArgumentError(
        'action $a cannot be created via POST /v1/logs: it is v2-recorded '
        '(or unknown) and upstream LogActionFromDomain rejects it',
      );
  }
}
```

Also update the doc comment on `toCreateLogEntryRequest` to add: `/// Throws [ArgumentError] for v2 session values and `LogAction.unknown` — the server records those itself.` Do **not** change `_toDomainLogAction` (it decodes a generated value; all six cases remain).

- [ ] **Step 4: Run tests to verify they pass**

Run: `flutter test test/domain/log_action_wire_test.dart`
Expected: PASS.

- [ ] **Step 5: Run the full suite — do not commit until green**

Run: `flutter analyze && flutter test`
Expected: analyze clean, full suite green (existing `log_entry_mapper_test.dart`, service/repository/bloc tests unaffected).

- [ ] **Step 6: Commit with caveman-commit**

Message:

```
feat(mappers): tolerant log action wire decode 16-21 + unknown

Accepts the v2 numeric band and labels 7-15 instead of throwing;
POST creation stays legacy-only per upstream ActionFromDomain.
```

Commit sequence as in Task 1 Step 8.

### Task 3: `logEntryFromRawMap` — raw JSON entry decoder

**Files:**
- Modify: `lib/domain/mappers/log_entry_mapper.dart`
- Create: `test/domain/log_entry_wire_test.dart`

- [ ] **Step 1: Write the failing raw-entry tests**

Create `test/domain/log_entry_wire_test.dart` with:

```dart
import 'package:flutter_test/flutter_test.dart';
import 'package:vipo/domain/models/log_action.dart';
import 'package:vipo/domain/models/log_entry.dart';
import 'package:vipo/domain/models/timer_mode.dart';
import 'package:vipo/domain/mappers/log_entry_mapper.dart';

void main() {
  group('logEntryFromRawMap', () {
    test('decodes a string-legacy action entry', () {
      final entry = logEntryFromRawMap({
        'id': 12,
        'action': 'start',
        'session': 'work',
        'timestamp': '2026-12-22T10:00:00Z',
      });
      expect(entry.id, '12');
      expect(entry.action, LogAction.start);
      expect(entry.pomodoroState, TimerMode.work);
      expect(entry.createdAt, DateTime.parse('2026-12-22T10:00:00Z'));
      expect(entry.rawAction, isNull);
    });

    test('round-trips every v2 session action from numeric wire form', () {
      final codes = [
        16, 17, 18, 19, 20, 21,
      ];
      final expected = [
        LogAction.sessionStarted,
        LogAction.sessionPaused,
        LogAction.sessionResumed,
        LogAction.sessionStopped,
        LogAction.sessionCancelled,
        LogAction.sessionAnnounced,
      ];
      for (var i = 0; i < codes.length; i++) {
        final entry = logEntryFromRawMap({
          'id': i,
          'action': codes[i],
          'session': 'short_break',
          'timestamp': '2026-12-22T10:00:0${i}Z',
        });
        expect(entry.action, expected[i], reason: 'code ${codes[i]}');
        expect(entry.rawAction, '${codes[i]}');
        expect(entry.pomodoroState, TimerMode.shortBreak);
      }
    });

    test('the landmine 7 is labeled, not thrown', () {
      final entry = logEntryFromRawMap({
        'id': 7,
        'action': 7,
        'session': 'work',
        'timestamp': '2026-12-22T10:00:00Z',
      });
      expect(entry.action, LogAction.unknown);
      expect(entry.rawAction, '7');
      expect(entry.createdAt, DateTime.parse('2026-12-22T10:00:00Z'));
    });

    test('numeric session codes 1-3 map like the API enum', () {
      expect(
          logEntryFromRawMap({
            'id': 1, 'action': 16, 'session': 1,
            'timestamp': '2026-12-22T10:00:00Z',
          }).pomodoroState,
          TimerMode.work);
      expect(
          logEntryFromRawMap({
            'id': 1, 'action': 16, 'session': 2,
            'timestamp': '2026-12-22T10:00:00Z',
          }).pomodoroState,
          TimerMode.shortBreak);
      expect(
          logEntryFromRawMap({
            'id': 1, 'action': 16, 'session': 3,
            'timestamp': '2026-12-22T10:00:00Z',
          }).pomodoroState,
          TimerMode.longBreak);
    });

    test('throws FormatException only for unusable id/session/timestamp', () {
      expect(() => logEntryFromRawMap({
            'id': 'bogus', 'action': 'start', 'session': 'work',
            'timestamp': '2026-12-22T10:00:00Z',
          }), throwsFormatException);
      expect(() => logEntryFromRawMap({
            'id': 1, 'action': 'start', 'session': 'not_a_session',
            'timestamp': '2026-12-22T10:00:00Z',
          }), throwsFormatException);
      expect(() => logEntryFromRawMap({
            'id': 1, 'action': 'start', 'session': 'work',
            'timestamp': 'not-a-date',
          }), throwsFormatException);
    });
  });
}
```

- [ ] **Step 2: Run test to verify it fails**

Run: `flutter test test/domain/log_entry_wire_test.dart`
Expected: FAIL — `logEntryFromRawMap` undefined.

- [ ] **Step 3: Implement the decoder in `log_entry_mapper.dart`**

Add to `lib/domain/mappers/log_entry_mapper.dart`. Add `import 'package:vipo/domain/models/timer_mode.dart';` at the top of the file (the existing `pomodoro_state_mapper.dart` import does not bring `TimerMode` into scope):

```dart
/// Decodes one raw `/v1/logs` JSON entry map into a domain [LogEntry],
/// tolerating every wire action form: legacy strings, numeric 1-6,
/// the v2 session band 16-21, and the 7-15 landmine band (labeled
/// `LogAction.unknown` with [LogEntry.rawAction] — never thrown).
///
/// Throws [FormatException] only when the entry has no usable
/// `id`, `session`, or `timestamp` — such entries cannot be recorded
/// at all and are skipped by the listing path. A landmine action alone
/// never throws.
LogEntry logEntryFromRawMap(Map<String, dynamic> json) {
  final idRaw = json['id'];
  final id = idRaw is int ? idRaw : int.tryParse('$idRaw');
  if (id == null) {
    throw const FormatException('log entry id is not an integer');
  }
  final timestamp = DateTime.parse(json['timestamp'] as String);
  return LogEntry(
    id: id.toString(),
    pomodoroState: _timerModeFromWire(json['session']),
    action: logActionFromWire(json['action']),
    createdAt: timestamp,
    rawAction: rawActionTextOf(json['action']),
  );
}

/// Literal wire text for a *numeric* raw action value, for
/// [LogEntry.rawAction]. Legacy string actions are already typed and
/// get `null`; numeric codes (v2 16-21 and the 7-15 landmine band) are
/// recorded so nothing is silently dropped.
String? rawActionTextOf(Object? raw) {
  if (raw is int) return raw.toString();
  if (raw is String && int.tryParse(raw) != null) return raw;
  return null;
}

TimerMode _timerModeFromWire(Object? raw) {
  if (raw is String) {
    switch (raw) {
      case 'work':
        return TimerMode.work;
      case 'short_break':
        return TimerMode.shortBreak;
      case 'long_break':
        return TimerMode.longBreak;
    }
  }
  final code = raw is int ? raw : int.tryParse(raw is String ? raw : '');
  switch (code) {
    case 1:
      return TimerMode.work;
    case 2:
      return TimerMode.shortBreak;
    case 3:
      return TimerMode.longBreak;
    default:
      throw FormatException('unrecognized log session: $raw');
  }
}
```

Note the existing generated `api.PomodoroState` wire strings are `work`, `short_break`, `long_break` — these same strings appear in raw JSON, so `_timerModeFromWire` covers both the raw strings and any legacy numeric session form.

- [ ] **Step 4: Run tests to verify they pass**

Run: `flutter test test/domain/log_entry_wire_test.dart`
Expected: PASS.

- [ ] **Step 5: Run the full suite — do not commit until green**

Run: `flutter analyze && flutter test`
Expected: analyze clean, full suite green.

- [ ] **Step 6: Commit with caveman-commit**

Message:

```
feat(mappers): decode raw /v1/logs entries, landmine-labeled

Raw JSON entry decode keeps Server truth authoritative; a bad
action labels unknown while unusable entries stay FormatException.
```

Commit sequence as in Task 1 Step 8.
