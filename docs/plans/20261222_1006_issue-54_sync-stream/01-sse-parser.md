# 01 — SSE frame parser & clock calibration

> **For agentic workers:** REQUIRED SUB-SKILL: Use supervised-plan-execution to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Pure Dart, transport-free building blocks for the v2 timer stream: an SSE frame parser that turns transport lines into `SseFrame`s (ignoring `: heartbeat` comments, per contract §2.3), and clock-calibration helpers implementing contract §3.3 (`offset = server_time − local_receipt_time`, `server_now = local_now − offset`) with second-level precision.

**Architecture:** Two focused modules. The parser is a stateful incremental object fed one transported line at a time; it emits at most one frame per blank line. Calibration is a tiny domain value class in `lib/domain/models/` so the stream client (sub-plan 02) and the future `TimerBloc` (#55) share one definition. Nothing here imports `dio` or the generated client — this sub-plan stays pure.

**Tech Stack:** Dart ^3.10.4, `flutter_test`. Referenced upstream doc: 4sp1/vipo-go `docs/client-contract.md` at `019d4321a57e7047c23b301f49744d5663854aae` (read-only reference; relevant clauses quoted in-line; never vendored into this repo).

---

### Task 1: SseFrame + SseParser

**Files:**
- Create: `lib/data/stream/sse_parser.dart`
- Test: `test/data/stream/sse_parser_test.dart`

- [ ] **Step 1: Write the failing test**

Create `test/data/stream/sse_parser_test.dart`:

```dart
import 'package:flutter_test/flutter_test.dart';
import 'package:vipo/data/stream/sse_parser.dart';

void main() {
  test('parses an event: state frame from its lines', () {
    final parser = SseParser();
    expect(parser.addLine('event: state'), isNull);
    expect(parser.addLine('data: {"status":"running"}'), isNull);
    expect(parser.addLine(''), isNull);

    expect(
      _oneFrame(parser, ['event: state', 'data: {"status":"running"}', '']),
      const SseFrame(event: 'state', data: '{"status":"running"}'),
    );
  });

  test('a completed frame clears state; a lone blank line emits nothing', () {
    final parser = SseParser();
    expect(
      _oneFrame(parser, ['event: ping', 'data: "{}"', '']),
      const SseFrame(event: 'ping', data: '{}'),
    );
    expect(parser.addLine(''), isNull);
  });

  test('data can precede event; data-less or event-less frames yield nothing',
      () {
    final dataFirst = SseParser();
    expect(
      _oneFrame(dataFirst, ['data: {"a":1}', 'event: state', '']),
      const SseFrame(event: 'state', data: '{"a":1}'),
    );

    final dataless = SseParser();
    expect(_oneFrame(dataless, ['event: state', '']), isNull);

    final eventless = SseParser();
    expect(_oneFrame(eventless, ['data: {"server_time":"x"}', '']), isNull);
  });

  test('ignores : heartbeat comment lines (contract §2.3)', () {
    final parser = SseParser();
    expect(parser.addLine(': heartbeat'), isNull);
    expect(
      _oneFrame(parser, [': heartbeat', 'event: ping', 'data: "{}"', '']),
      const SseFrame(event: 'ping', data: '{}'),
    );
  });

  test('multi-line data accumulates joined by newlines', () {
    final parser = SseParser();
    expect(
      _oneFrame(parser, ['event: state', 'data: line1', 'data: line2', '']),
      const SseFrame(event: 'state', data: 'line1\nline2'),
    );
  });

  test('strips a trailing carriage return the transport may carry', () {
    final parser = SseParser();
    expect(
      _oneFrame(parser, ['event: state\r', 'data: x\r', '']),
      const SseFrame(event: 'state', data: 'x'),
    );
  });

  test('parses two consecutive frames back-to-back in one parser', () {
    final parser = SseParser();
    final first = _oneFrame(
      parser,
      ['event: ping', 'data: {"server_time":"2026-12-22T10:00:00Z"}', ''],
    );
    final second = _oneFrame(
      parser,
      ['event: state', 'data: {"status":"idle"}', ''],
    );
    expect(
      first,
      const SseFrame(
        event: 'ping',
        data: '{"server_time":"2026-12-22T10:00:00Z"}',
      ),
    );
    expect(second, const SseFrame(event: 'state', data: '{"status":"idle"}'));
  });

  test('unknown field lines (id:, retry:) are ignored, not interpreted', () {
    final parser = SseParser();
    expect(
      _oneFrame(parser, ['id: 42', 'retry: 5000', 'event: state', '']),
      const SseFrame(event: 'state', data: ''),
    );
  });

  test('frame fields are exact matches against the input', () {
    final parser = SseParser();
    final inner = '{"status":"running","duration_ms":1200000,'
        '"pauses":[],"server_time":"2026-12-22T10:00:00Z"}';
    expect(
      _oneFrame(parser, ['event: state', 'data: $inner', '']),
      const SseFrame(event: 'state', data: inner),
    );
  });
}

/// Feeds [lines] one by one and returns the first frame produced, or null
/// when no frame was completed by the end of [lines].
SseFrame? _oneFrame(SseParser parser, List<String> lines) {
  for (final line in lines) {
    final frame = parser.addLine(line);
    if (frame != null) return frame;
  }
  return null;
}
```

- [ ] **Step 2: Run test to verify it fails**

Run: `flutter test test/data/stream/sse_parser_test.dart`
Expected: FAIL with `Error: Not found: 'package:vipo/data/stream/sse_parser.dart'`.

- [ ] **Step 3: Write the parser**

Create `lib/data/stream/sse_parser.dart`:

```dart
/// One complete SSE event, de-framed per the vipo-go `docs/client-contract.md`
/// §2.3 (`event:` name + `data:` payload). `event` carries the raw name
/// (`state` / `ping` at the time of writing); mapping to domain types is the
/// caller's job.
class SseFrame {
  const SseFrame({required this.event, required this.data});

  final String event;
  final String data;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SseFrame && other.event == event && other.data == data;

  @override
  int get hashCode => Object.hash(event, data);

  @override
  String toString() => 'SseFrame(event: $event, data: $data)';
}

/// Incremental parser for the server's SSE line stream.
///
/// Contract facts baked in (client-contract §2.3, `019d4321`):
/// - The server emits only `event: state`, `event: ping`, and `: heartbeat`
///   comment lines. Comment lines are dropped here.
/// - There are no `id:` lines and no `Retry:` field; neither is
///   interpreted — unrecognized field lines are ignored silently, because
///   any new server-side feature must land in the contract doc first (§8.2).
/// - No `Last-Event-ID` / replay logic exists client-side (sub-plan 02).
class SseParser {
  String? _event;
  final List<String> _dataLines = <String>[];

  /// Feeds one transported line (trailing newline already removed by the
  /// transport; a carriage return is stripped here). Returns a completed
  /// [SseFrame] when a blank line terminates an event, otherwise null.
  SseFrame? addLine(String rawLine) {
    var line = rawLine;
    if (line.endsWith('\r')) {
      line = line.substring(0, line.length - 1);
    }

    if (line.startsWith(':')) {
      return null; // ': heartbeat' comments (§2.3)
    }
    if (line.startsWith('event:')) {
      _event = _fieldValue(line, 6);
      return null;
    }
    if (line.startsWith('data:')) {
      _dataLines.add(_fieldValue(line, 5));
      return null;
    }

    if (line.isEmpty) {
      final event = _event;
      final data = List<String>.from(_dataLines);
      _event = null;
      _dataLines.clear();
      if (event == null || data.isEmpty) {
        return null;
      }
      return SseFrame(event: event, data: data.join('\n'));
    }

    return null; // 'id:' / 'retry:' / unknown fields are deliberately unused
  }

  static String _fieldValue(String line, int prefixLength) {
    var value = line.substring(prefixLength);
    if (value.startsWith(' ')) {
      value = value.substring(1);
    }
    return value;
  }
}
```

- [ ] **Step 4: Run test to verify it passes + analyze clean**

Run: `flutter test test/data/stream/sse_parser_test.dart && flutter analyze`
Expected: PASS (9 tests); `flutter analyze` reports no issues.

- [ ] **Step 5: Commit with caveman-commit**

Message:

```
feat(data): SSE frame parser for v2 timer stream
```

Commit sequence per `core-commands`:

1. `mktemp`
2. Read the temp file (required even though empty)
3. Write the commit message to the temp file
4. `jj describe --stdin < "/tmp/tmp.XXXXXX" && rm "/tmp/tmp.XXXXXX" && jj new`

### Task 2: ClockOffset calibration helpers

**Files:**
- Create: `lib/domain/models/clock_offset.dart`
- Test: `test/domain/clock_offset_test.dart`

- [ ] **Step 1: Write the failing test**

Create `test/domain/clock_offset_test.dart`:

```dart
import 'package:flutter_test/flutter_test.dart';
import 'package:vipo/domain/models/clock_offset.dart';

final t0 = DateTime.parse('2026-12-22T10:00:00Z');
final t1 = DateTime.parse('2026-12-22T10:00:20Z');

void main() {
  test('offset is server_time − local_receipt_time (positive when the server is ahead)', () {
    final offset = ClockOffset.from(serverTime: t1, localReceiptTime: t0);
    expect(offset.value, const Duration(seconds: 20));
  });

  test('server_now renders local_now − offset (contract §3.3)', () {
    final offset = ClockOffset.from(
      serverTime: DateTime.parse('2026-12-22T10:01:00Z'),
      localReceiptTime: DateTime.parse('2026-12-22T10:01:30Z'),
    );
    // The server clock trails the local clock by 30 s in this scenario: the
    // sign convention offset = server − receipt makes the offset negative,
    // and server_now = local_now − offset renders 30 s into the future.
    final serverNow = offset.serverNow(
      DateTime.parse('2026-12-22T12:00:00Z'),
    );
    expect(serverNow, DateTime.parse('2026-12-22T12:00:30Z'));
  });

  test('zero-offset renders server_now == local_now', () {
    final offset = ClockOffset.from(serverTime: t0, localReceiptTime: t0);
    expect(offset.value, Duration.zero);
    expect(offset.serverNow(t0), t0);
  });

  test('second-level precision: sub-second receipt differences are ignored',
      () {
    // The server truncates all wire time to whole seconds (§3.1); calibration
    // must beat 1 s, not chase milliseconds. A receipt within the same second
    // of the server timestamp keeps a zero offset.
    final offset = ClockOffset.from(
      serverTime: DateTime.parse('2026-12-22T10:00:00Z'),
      localReceiptTime: DateTime.parse('2026-12-22T10:00:00.400Z'),
    );
    expect(offset.value, Duration.zero);
  });

  test('equality is value-based, manual style (association: fact_tuple.dart)',
      () {
    final a = ClockOffset.from(serverTime: t1, localReceiptTime: t0);
    final b = ClockOffset.from(serverTime: t1, localReceiptTime: t0);
    final c = ClockOffset.from(serverTime: t0, localReceiptTime: t0);
    expect(a, equals(b));
    expect(a, isNot(equals(c)));
  });
}
```

- [ ] **Step 2: Run test to verify it fails**

Run: `flutter test test/domain/clock_offset_test.dart`
Expected: FAIL with `Error: Not found: 'package:vipo/domain/models/clock_offset.dart'`.

- [ ] **Step 3: Write the calibration helpers**

Create `lib/domain/models/clock_offset.dart`:

```dart
/// Per-event clock calibration from the v2 timer stream (vipo-go
/// `docs/client-contract.md` §3.3): from every received event (state or
/// ping), compute `offset = server_time − local_receipt_time` and render
/// `server_now = local_now − offset`. Only deltas against the calibrated
/// server clock are trusted; the local absolute clock never produces
/// countdown numbers.
class ClockOffset {
  const ClockOffset(this.value);

  /// Derives calibration from one event's server timestamp and the wall time
  /// it was received. Second-level precision (§3.1/§6): receipt sub-seconds
  /// are floored so a same-second receipt yields `Duration.zero`.
  factory ClockOffset.from({
    required DateTime serverTime,
    required DateTime localReceiptTime,
  }) {
    var receipt = localReceiptTime.toUtc();
    if (receipt.millisecond != 0 || receipt.microsecond != 0) {
      receipt = receipt.subtract(
        Duration(
          milliseconds: receipt.millisecond,
          microseconds: receipt.microsecond,
        ),
      );
    }
    return ClockOffset(serverTime.difference(receipt));
  }

  final Duration value;

  /// Server-known time as rendered at [localNow] by this calibration.
  DateTime serverNow(DateTime localNow) => localNow.subtract(value);

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ClockOffset && other.value == value;

  @override
  int get hashCode => value.hashCode;

  @override
  String toString() => 'ClockOffset($value)';
}
```

Sign-convention note for later consumers: `offset = server − receipt`, so `server_now = local_now − offset`. A server 30 s *behind* the local clock produces a *negative* offset; the test ordering above exercises both signs (server in the past renders `server_now` ahead of `local_now`… precisely as the two subtraction cases above show).

- [ ] **Step 4: Run test to verify it passes + analyze clean**

Run: `flutter test test/domain/clock_offset_test.dart && flutter analyze`
Expected: PASS (5 tests); `flutter analyze` reports no issues.

- [ ] **Step 5: Commit with caveman-commit**

Message:

```
feat(domain): clock-offset calibration helpers
```

Commit sequence per `core-commands`: `mktemp` → Read → Write message → `jj describe --stdin < "/tmp/tmp.XXXXXX" && rm "/tmp/tmp.XXXXXX" && jj new`.
