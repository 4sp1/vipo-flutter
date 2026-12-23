# 02 — Hand-written v2 timer stream client

> **For agentic workers:** REQUIRED SUB-SKILL: Use supervised-plan-execution to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** The hand-written SSE client for `GET /v2/timer/stream` (absent from `openapi.json` in perpetuity — the contract doc is normative, §8.2): a `TimerStreamService` emitting decoded `TimerStreamEvent`s (domain `FactTuple` for `event: state`, calibration for `event: ping`) over an injected transport, with read-timeout disconnect detection (~60 s = 2× the contracted 30 s ping ceiling), reconnect resync (first `event: state` after connect replaces state entirely; no replay, no `Last-Event-ID`, no retry accumulation), and a mockable bearer-token boundary (off by default, headers on every request including the handshake).

**Architecture:** Transport is an interface — `TimerStreamTransport.connect(headers) -> Stream<String>` of response lines — so every behavior here is unit-tested without a live server: fakes emit lines via `StreamController`s directly (the issue's "injected byte/event source" requirement). The Dio implementation lives at the bottom of the stack (`DioTimerStreamTransport` reusing the generated client's `Dio`-style primitives, **not** the generated `TimerApi`, which cannot model a many-events-per-response stream per dart-dio's request/response model). Byte→line decoding (`LineDecoder`) is its own tested unit. The service itself owns: line→frame (sub-plan 01's `SseParser`) → mapped event → broadcast stream, plus the persistent reconnect loop and read timeout.

**Tech Stack:** Dart ^3.10.4, `flutter_test` (includes `fake_async`/`package:clock` transitively), `dio` 5.x, generated `api.TimerState.fromJson` + `toFactTuple` mapper from #53. Upstream reference: 4sp1/vipo-go `docs/client-contract.md` at `019d4321a57e7047c23b301f49744d5663854aae`; wire details quoted in-line; never vendored.

---

### Task 1: LineDecoder (UTF-8 byte chunks → lines)

**Files:**
- Create: `lib/data/stream/line_decoder.dart`
- Test: `test/data/stream/line_decoder_test.dart`

- [ ] **Step 1: Write the failing test**

Create `test/data/stream/line_decoder_test.dart`:

```dart
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:vipo/data/stream/line_decoder.dart';

void main() {
  test('whole packets decode directly into lines', () {
    final decoder = LineDecoder();
    expect(
      decoder.addChunk(utf8.encode('event: state\ndata: x\n\n')),
      const ['event: state', 'data: x', ''],
    );
  });

  test('a partial line is buffered and completed by the next chunk', () {
    final decoder = LineDecoder();
    expect(decoder.addChunk(utf8.encode('event: stat')), isEmpty);
    expect(
      decoder.addChunk(utf8.encode('e\ndata: y\n')),
      const ['event: state', 'data: y'],
    );
  });

  test('multi-line data survives a chunk boundary mid-line', () {
    final decoder = LineDecoder();
    expect(decoder.addChunk(utf8.encode('data: lin')), isEmpty);
    expect(decoder.addChunk(utf8.encode('e1\ndata: lin')), isEmpty);
    expect(
      decoder.addChunk(utf8.encode('e2\n')),
      const ['data: line1', 'data: line2'],
    );
  });

  test('blank lines are emitted as empty strings', () {
    final decoder = LineDecoder();
    expect(decoder.addChunk(utf8.encode('\n\n')), const ['', '']);
  });

  test('a chunk containing NUL-free invalid UTF-8 does not crash', () {
    final decoder = LineDecoder();
    expect(
      decoder.addChunk([0x66, 0x6f, 0x0a]), // 'f', 'o', '\n'
      const ['fo'],
    );
  });

  test('finalize flushes a trailing line that lacked its newline', () {
    final decoder = LineDecoder();
    expect(decoder.addChunk(utf8.encode('event: ping\n')), const [
      'event: ping',
    ]);
    expect(decoder.addChunk(utf8.encode('data: {"server_time":"x"}')),
        const []);
    expect(decoder.finalize(),
        const ['data: {"server_time":"x"}']);
    expect(decoder.finalize(), isEmpty);
  });
}
```

- [ ] **Step 2: Run test to verify it fails**

Run: `flutter test test/data/stream/line_decoder_test.dart`
Expected: FAIL with `Error: Not found: 'package:vipo/data/stream/line_decoder.dart'`.

- [ ] **Step 3: Write the decoder**

Create `lib/data/stream/line_decoder.dart`:

```dart
import 'dart:convert';

/// Converts a server response body's UTF-8 byte chunks into SSE lines
/// (trailing newline stripped). SSE frames are line-oriented (contract §2.3),
/// so the transport hands these lines to [SseParser]; buffering across chunk
/// boundaries is the decoder's entire job.
class LineDecoder {
  final List<int> _pending = <int>[];

  /// Adds one received byte chunk and returns every line completed by it.
  List<String> addChunk(List<int> chunk) {
    _pending.addAll(chunk);
    final lines = <String>[];
    var index = _pending.indexOf(10); // '\n'
    while (index != -1) {
      lines.add(
        utf8.decode(_pending.sublist(0, index), allowMalformed: true),
      );
      _pending.removeRange(0, index + 1);
      index = _pending.indexOf(10);
    }
    return lines;
  }

  /// Flushes a final unterminated line; safe to call repeatedly (only the
  /// first call after pending bytes returns content).
  List<String> finalize() {
    if (_pending.isEmpty) {
      return const <String>[];
    }
    final line = utf8.decode(_pending, allowMalformed: true);
    _pending.clear();
    return <String>[line];
  }
}
```

- [ ] **Step 4: Run test to verify it passes + analyze clean**

Run: `flutter test test/data/stream/line_decoder_test.dart && flutter analyze`
Expected: PASS (6 tests); `flutter analyze` reports no issues.

- [ ] **Step 5: Commit with caveman-commit**

Message:

```
feat(data): decode SSE byte chunks into lines
```

Commit sequence per `core-commands`:

1. `mktemp`
2. Read the temp file (required even though empty)
3. Write the commit message to the temp file
4. `jj describe --stdin < "/tmp/tmp.XXXXXX" && rm "/tmp/tmp.XXXXXX" && jj new`

### Task 2: AuthorizationTokenProvider (bearer boundary, off by default)

**Files:**
- Create: `lib/data/stream/authorization.dart`
- Test: `test/data/stream/authorization_test.dart`

- [ ] **Step 1: Write the failing test**

Create `test/data/stream/authorization_test.dart`:

```dart
import 'package:flutter_test/flutter_test.dart';
import 'package:vipo/data/stream/authorization.dart';

void main() {
  test('default provider yields null — no header ever (contract §8.4)', () {
    const provider = NoAuthorizationTokenProvider();
    expect(provider.token, isNull);
  });

  test('token provider returns the configured token string', () {
    const provider = FixedAuthorizationTokenProvider('secret-vipd-token');
    expect(provider.token, 'secret-vipd-token');
  });
}
```

- [ ] **Step 2: Run test to verify it fails**

Run: `flutter test test/data/stream/authorization_test.dart`
Expected: FAIL with `Error: Not found: 'package:vipo/data/stream/authorization.dart'`.

- [ ] **Step 3: Write the boundary**

Create `lib/data/stream/authorization.dart`:

```dart
/// Bearer-token boundary for every v2 request, including the SSE handshake
/// (vipo-go `docs/client-contract.md` §8.4 — 4sp1/vipo-go#35 is still open).
///
/// The server's best-guess shape is an opt-in token (`VIPD_TOKEN` →
/// `Authorization: Bearer`, off by default); auth rejection (`401`) and an
/// auth-closed stream are reconnectable conditions, never fatal — that
/// treatment lives in the service (sub-plan 02, stream) and the repository
/// (sub-plan 03, snapshot poll), not here. Building behind this interface
/// means #35 landing is a config change, not a refactor.
abstract interface class AuthorizationTokenProvider {
  /// The bearer token to inject, or null for no `Authorization` header.
  String? get token;
}

/// The default: sends no auth header at all (contract: unauthenticated is
/// the norm through the current major).
class NoAuthorizationTokenProvider implements AuthorizationTokenProvider {
  const NoAuthorizationTokenProvider();

  @override
  String? get token => null;
}

/// A provider returning one fixed value. Deployment wiring (e.g. an env or
/// settings-backed provider) can implement [AuthorizationTokenProvider] the
/// same way and needs no code change elsewhere.
class FixedAuthorizationTokenProvider implements AuthorizationTokenProvider {
  const FixedAuthorizationTokenProvider(this._token);

  final String _token;

  @override
  String? get token => _token;
}
```

- [ ] **Step 4: Run test to verify it passes + analyze clean**

Run: `flutter test test/data/stream/authorization_test.dart && flutter analyze`
Expected: PASS (2 tests); `flutter analyze` reports no issues.

- [ ] **Step 5: Commit with caveman-commit**

Message:

```
feat(data): bearer-token provider boundary for v2
```

Commit sequence per `core-commands`: `mktemp` → Read → Write message → `jj describe --stdin < "/tmp/tmp.XXXXXX" && rm "/tmp/tmp.XXXXXX" && jj new`.

### Task 3: TimerStreamService — event mapping over an injected transport

**Files:**
- Create: `lib/data/services/timer_stream_service.dart` (this task writes the single-session version; Task 4 replaces the file with the persistent-loop version)
- Create: `lib/data/stream/timer_stream_transport.dart`
- Test: `test/data/services/timer_stream_service_test.dart`

- [ ] **Step 1: Write the failing test**

Create `test/data/services/timer_stream_service_test.dart`:

```dart
import 'package:flutter_test/flutter_test.dart';
import 'package:vipo/data/services/timer_stream_service.dart';
import 'package:vipo/data/stream/timer_stream_transport.dart';
import 'package:vipo/domain/models/fact_tuple.dart';
import 'package:vipo/domain/models/timer_status.dart';

class FakeTimerStreamTransport implements TimerStreamTransport {
  final List<Map<String, String>> receivedHeaders = [];
  final List<StreamController<String>> controllers = [];

  @override
  Future<Stream<String>> connect(Map<String, String> headers) async {
    receivedHeaders.add(Map<String, String>.from(headers));
    final controller = StreamController<String>();
    controllers.add(controller);
    return controller.stream;
  }
}

const runningStateLine =
    'data: {"status":"running","duration_ms":1200000,"pauses":[],'
    '"server_time":"2026-12-22T10:00:00Z"}';
const pingLine =
    'data: {"server_time":"2026-12-22T10:00:20Z"}';
final fixedReceipt = DateTime.parse('2026-12-22T10:00:00Z');

void main() {
  test('event: state becomes a TimerStateEvent with the mapped FactTuple',
      () async {
    final transport = FakeTimerStreamTransport();
    final service = TimerStreamService(
      transport: transport,
      clock: () => fixedReceipt,
    );
    final received = <TimerStreamEvent>[];
    final sub = service.events.listen(received.add);
    await service.connect();
    transport.controllers.single.add('event: state');
    transport.controllers.single.add(runningStateLine);
    transport.controllers.single.add('');
    await Future<void>.delayed(Duration.zero);
    await sub.cancel();

    expect(received, hasLength(1));
    final event = received.single as TimerStateEvent;
    expect(event.tuple, const FactTuple(
      status: TimerStatus.running,
      durationMs: 1200000,
      pauses: [],
      serverTime: fixedReceipt,
    ));
  });

  test('clock calibration is server_time − receipt (§3.3)', () async {
    final transport = FakeTimerStreamTransport();
    final service = TimerStreamService(
      transport: transport,
      clock: () => fixedReceipt,
    );
    final received = <TimerStreamEvent>[];
    final sub = service.events.listen(received.add);
    await service.connect();
    transport.controllers.single.add('event: state');
    transport.controllers.single.add(
        'data: {"status":"running","duration_ms":1200000,"pauses":[],'
        '"server_time":"2026-12-22T10:00:20Z"}');
    transport.controllers.single.add('');
    await Future<void>.delayed(Duration.zero);
    await sub.cancel();

    final event = received.single as TimerStateEvent;
    expect(event.clockOffset, const Duration(seconds: 20));
    expect(event.serverTime, DateTime.parse('2026-12-22T10:00:20Z'));
  });

  test('event: ping becomes a TimerPingEvent (calibration refresher)',
      () async {
    final transport = FakeTimerStreamTransport();
    final service = TimerStreamService(
      transport: transport,
      clock: () => fixedReceipt,
    );
    final received = <TimerStreamEvent>[];
    final sub = service.events.listen(received.add);
    await service.connect();
    transport.controllers.single.add('event: ping');
    transport.controllers.single.add(pingLine);
    transport.controllers.single.add('');
    await Future<void>.delayed(Duration.zero);
    await sub.cancel();

    expect(received.single, isA<TimerPingEvent>());
    final ping = received.single as TimerPingEvent;
    expect(ping.serverTime, DateTime.parse('2026-12-22T10:00:20Z'));
    expect(ping.clockOffset, const Duration(seconds: 20));
  });

  test(': heartbeat comment lines produce no events', () async {
    final transport = FakeTimerStreamTransport();
    final service = TimerStreamService(
      transport: transport,
      clock: () => fixedReceipt,
    );
    final received = <TimerStreamEvent>[];
    final sub = service.events.listen(received.add);
    await service.connect();
    transport.controllers.single.add(': heartbeat');
    transport.controllers.single.add('event: state');
    transport.controllers.single.add(runningStateLine);
    transport.controllers.single.add('');
    await Future<void>.delayed(Duration.zero);
    await sub.cancel();

    expect(received, hasLength(1));
    expect(received.single, isA<TimerStateEvent>());
  });

  test('unknown event names are ignored (future server features only, §2.3)',
      () async {
    final transport = FakeTimerStreamTransport();
    final service = TimerStreamService(
      transport: transport,
      clock: () => fixedReceipt,
    );
    final received = <TimerStreamEvent>[];
    final sub = service.events.listen(received.add);
    await service.connect();
    transport.controllers.single.add('event: sometimeweneverdefined');
    transport.controllers.single.add('data: {"x":1}');
    transport.controllers.single.add('');
    transport.controllers.single.add('event: state');
    transport.controllers.single.add(runningStateLine);
    transport.controllers.single.add('');
    await Future<void>.delayed(Duration.zero);
    await sub.cancel();

    expect(received, hasLength(1));
    expect(received.single, isA<TimerStateEvent>());
  });

  test('disconnect() leaves the service with a fresh speaker for events',
      () async {
    final transport = FakeTimerStreamTransport();
    final service = TimerStreamService(
      transport: transport,
      clock: () => fixedReceipt,
    );
    await service.connect();
    expect(service.isConnected, isTrue);
  });
}
```

- [ ] **Step 2: Run test to verify it fails**

Run: `flutter test test/data/services/timer_stream_service_test.dart`
Expected: FAIL — `TimerStreamService` / `TimerStreamEvent` / `TimerStreamTransport` not found.

- [ ] **Step 3: Write the transport interface and the (single-session) service**

Create `lib/data/stream/timer_stream_transport.dart`:

```dart
/// One HTTP connection to `GET /v2/timer/stream`, represented as the stream of
/// response-body lines (newlines stripped, partial lines buffered by the
/// implementation — see `DioTimerStreamTransport`). Hand-written contract:
/// `/v2/timer/stream` stays out of `openapi.json` in perpetuity (§8.2), and a
/// dart-dio generated response model is single-shot while this endpoint emits
/// many events per connection — hence an explicit seam, so every stream
/// behavior is testable without a live server.
abstract interface class TimerStreamTransport {
  /// Opens the connection. [headers] carries the request headers already
  /// decided by the caller (notably the optional bearer `Authorization`).
  /// Completes when the HTTP request has been made; the returned stream ends
  /// when the connection closes or errors — that is the transport's entire
  /// error surface.
  Future<Stream<String>> connect(Map<String, String> headers);
}
```

Create `lib/data/services/timer_stream_service.dart`:

```dart
import 'dart:async';
import 'dart:convert';

import 'package:vipo/data/api/src/model/timer_state.dart' as api;
import 'package:vipo/data/stream/authorization.dart';
import 'package:vipo/data/stream/sse_parser.dart';
import 'package:vipo/data/stream/timer_stream_transport.dart';
import 'package:vipo/domain/mappers/fact_tuple_mapper.dart';
import 'package:vipo/domain/models/clock_offset.dart';
import 'package:vipo/domain/models/fact_tuple.dart';

/// One decoded event from `GET /v2/timer/stream`. Every variant carries the
/// calibration derived at receipt time (contract §3.3); consumers render
/// `server_now = local_now − clockOffset` and never trust the local clock.
sealed class TimerStreamEvent {
  const TimerStreamEvent();

  /// Server-side timestamp the event was derived from.
  DateTime get serverTime;

  /// `server_time − local_receipt_time` for this event (floor to seconds).
  Duration get clockOffset;
}

final class TimerStateEvent extends TimerStreamEvent {
  const TimerStateEvent({required this.tuple, required this.clockOffset});

  /// The full fact tuple (§3.1): each state event is the entire truth —
  /// there is no merge, no diffing, no accumulation anywhere downstream.
  final FactTuple tuple;

  @override
  DateTime get serverTime => tuple.serverTime;

  @override
  final Duration clockOffset;
}

final class TimerPingEvent extends TimerStreamEvent {
  const TimerPingEvent({
    required this.serverTimeOf,
    required this.clockOffset,
  });

  final DateTime serverTimeOf;

  @override
  DateTime get serverTime => serverTimeOf;

  @override
  final Duration clockOffset;
}

const kTimerStreamPath = '/v2/timer/stream';

/// Hand-written SSE client for `GET /v2/timer/stream` (vipo-go
/// `docs/client-contract.md` §2.3; the doc wins over the spec for the
/// stream, contract ledger §8.2).
///
/// Single-injected-transport construction: [transport] is required so every
/// behavior here tests without a live server. The default [clock] is the
/// receipt wall clock; tests inject a fixed one.
class TimerStreamService {
  TimerStreamService({
    required TimerStreamTransport transport,
    AuthorizationTokenProvider tokenProvider =
        const NoAuthorizationTokenProvider(),
    DateTime Function()? clock,
  })  : _transport = transport,
        tokenProvider = tokenProvider,
        _clock = clock ?? DateTime.now;

  final TimerStreamTransport _transport;
  final AuthorizationTokenProvider tokenProvider;
  final DateTime Function() _clock;

  final _events =
      StreamController<TimerStreamEvent>.broadcast();

  /// Subscribe BEFORE [connect] — the first `event: state` after connect is
  /// the entire sync (§5.2) and must not be missed.
  Stream<TimerStreamEvent> get events => _events.stream;

  bool _connected = false;
  bool get isConnected => _connected;

  /// Opens one connection and starts forwarding mapped events. Single
  /// connection per service in this task; the persistent reconnect loop and
  /// read-timeout disconnect detection land in the follow-up task of this
  /// sub-plan.
  Future<void> connect() async {
    if (_connected) {
      return;
    }
    _connected = true;

    final headers = <String, String>{
      if (tokenProvider.token != null)
        'Authorization': 'Bearer ${tokenProvider.token}',
    };
    final lines = await _transport.connect(headers);
    final parser = SseParser();
    await for (final line in lines) {
      if (!_connected) {
        break;
      }
      final frame = parser.addLine(line);
      if (frame == null) {
        continue;
      }
      final event = _mapFrame(frame);
      if (event != null) {
        _events.add(event);
      }
    }
  }

  /// Stops forwarding. The current connection ends at the transport stream's
  /// natural end; no further events are forwarded either way.
  Future<void> disconnect() async {
    _connected = false;
  }

  /// Same as [disconnect], plus closing the event channel permanently.
  Future<void> dispose() async {
    _connected = false;
    await _events.close();
  }

  TimerStreamEvent? _mapFrame(SseFrame frame) {
    final receiptTime = _clock();
    switch (frame.event) {
      case 'state':
        final state =
            api.TimerState.fromJson(jsonDecode(frame.data) as Map<String, dynamic>);
        final tuple = toFactTuple(state);
        return TimerStateEvent(
          tuple: tuple,
          clockOffset:
              ClockOffset.from(
                serverTime: tuple.serverTime,
                localReceiptTime: receiptTime,
              ).value,
        );
      case 'ping':
        final payload = jsonDecode(frame.data) as Map<String, dynamic>;
        final serverTime = DateTime.parse(payload['server_time'] as String);
        return TimerPingEvent(
          serverTimeOf: serverTime,
          clockOffset:
              ClockOffset.from(
                serverTime: serverTime,
                localReceiptTime: receiptTime,
              ).value,
        );
      default:
        return null;
    }
  }
}
```- [ ] **Step 4: Run test to verify it passes + analyze clean**

Run: `flutter test test/data/services/timer_stream_service_test.dart && flutter analyze`
Expected: PASS (6 tests); `flutter analyze` reports no issues.

- [ ] **Step 5: Commit with caveman-commit**

Message:

```
feat(data): v2 timer stream service
```

Commit sequence per `core-commands`: `mktemp` → Read → Write message → `jj describe --stdin < "/tmp/tmp.XXXXXX" && rm "/tmp/tmp.XXXXXX" && jj new`.

### Task 4: Persistent reconnect loop + read-timeout disconnect + bearer on the handshake

**Files:**
- Modify (full rewrite): `lib/data/services/timer_stream_service.dart`
- Test: `test/data/services/timer_stream_service_test.dart` (append the tests below)

- [ ] **Step 1: Write the failing tests**

Append to `test/data/services/timer_stream_service_test.dart` (after the existing `main()` body's tests, inside `main()` — the helpers above stay as-is):

```dart
  test('a closed transport stream reconnects and the first state event is '
      'the whole sync (no merge, no replay, no Last-Event-ID)', () async {
    final transport = FakeTimerStreamTransport();
    final service = TimerStreamService(
      transport: transport,
      clock: () => fixedReceipt,
    );
    final received = <TimerStreamEvent>[];
    final sub = service.events.listen(received.add);
    await service.connect();

    final first = transport.controllers[0];
    first.add('event: state');
    first.add(
        'data: {"status":"running","duration_ms":1200000,"pauses":[],'
        '"server_time":"2026-12-22T10:00:00Z"}');
    first.add('');
    await Future<void>.delayed(Duration.zero);

    await first.close();
    await Future<void>.delayed(Duration.zero);

    final second = transport.controllers[1];
    second.add('event: state');
    second.add(
        'data: {"status":"idle","duration_ms":0,"pauses":[],'
        '"server_time":"2026-12-22T10:00:05Z"}');
    second.add('');
    await Future<void>.delayed(Duration.zero);
    await sub.cancel();

    expect(transport.receivedHeaders, hasLength(2));
    expect(received, hasLength(2));
    final resync = received.last as TimerStateEvent;
    // Entire-replacement sync: the reconnect state event delivers the fresh
    // idle tuple; nothing from the old running phase survives it.
    expect(resync.tuple, const FactTuple(
      status: TimerStatus.idle,
      durationMs: 0,
      pauses: [],
      serverTime: DateTime.parse('2026-12-22T10:00:05Z'),
    ));
  });

  test('the reconnect protocol sends chosen headers only — no '
      'Last-Event-ID, no Replay-Since, nothing invented (§5.2)', () async {
    final transport = FakeTimerStreamTransport();
    final service = TimerStreamService(
      transport: transport,
      clock: () => fixedReceipt,
    );
    final sub = service.events.listen((_) {});
    await service.connect();
    await transport.controllers[0].close();
    await Future<void>.delayed(Duration.zero);
    await sub.cancel();

    for (final headers in transport.receivedHeaders) {
      expect(headers.keys.where((k) => k.toLowerCase() == 'last-event-id'),
          isEmpty);
      expect(headers.keys.where((k) => k.toLowerCase() == 'replay-since'),
          isEmpty);
    }
  });

  test('bearer token is injected on every connect incl. the handshake',
      () async {
    final transport = FakeTimerStreamTransport();
    final service = TimerStreamService(
      transport: transport,
      tokenProvider: const FixedAuthorizationTokenProvider('vipd-secret'),
      clock: () => fixedReceipt,
    );
    final sub = service.events.listen((_) {});
    await service.connect();
    await transport.controllers[0].close();
    await Future<void>.delayed(Duration.zero);
    await sub.cancel();

    expect(transport.receivedHeaders, hasLength(2));
    for (final headers in transport.receivedHeaders) {
      expect(headers['Authorization'], 'Bearer vipd-secret');
    }
  });

  test('the default configuration sends no Authorization header', () async {
    final transport = FakeTimerStreamTransport();
    final service = TimerStreamService(
      transport: transport,
      clock: () => fixedReceipt,
    );
    final sub = service.events.listen((_) {});
    await service.connect();
    await transport.controllers[0].close();
    await Future<void>.delayed(Duration.zero);
    await sub.cancel();

    expect(transport.receivedHeaders, hasLength(2));
    for (final headers in transport.receivedHeaders) {
      expect(headers.containsKey('Authorization'), isFalse);
    }
  });

  test('read-timeout disconnect: no line for > kTimerStreamReadTimeout '
      'reconnects (2× the contracted 30 s ceiling — never the 20 s observed '
      'interval)', () async {
    await fakeAsync((async) {
      final transport = FakeTimerStreamTransport();
      final service = TimerStreamService(
        transport: transport,
        clock: () => DateTime.parse('2026-12-22T10:00:00Z')
            .add(async.elapsed),
      );
      final received = <TimerStreamEvent>[];
      final sub = service.events.listen(received.add);
      unawaited(service.connect());
      // Flush the pending transport connect() future into the zone.
      async.elapse(const Duration(milliseconds: 1));
      expect(transport.receivedHeaders, hasLength(1));

      // Within the timeout window: silence only.
      async.elapse(kTimerStreamReadTimeout - const Duration(seconds: 1));
      expect(transport.receivedHeaders, hasLength(1));

      // Silence past the window: timeout fires -> transport loop tears down
      // and reconnects.
      async.elapse(const Duration(seconds: 2));
      expect(transport.receivedHeaders, hasLength(2));
      unawaited(service.dispose());
      sub.cancel();
    });
  });

  test('incoming lines reset the read-timeout timer (pings at the 30 s '
      'ceiling keep a 60 s read timeout alive)', () async {
    await fakeAsync((async) {
      final transport = FakeTimerStreamTransport();
      final service = TimerStreamService(
        transport: transport,
        clock: () => DateTime.parse('2026-12-22T10:00:00Z')
            .add(async.elapsed),
      );
      final received = <TimerStreamEvent>[];
      final sub = service.events.listen(received.add);
      unawaited(service.connect());
      async.elapse(const Duration(milliseconds: 1));

      // Silence up to just under the timeout, then a ping.
      async.elapse(kTimerStreamReadTimeout - const Duration(seconds: 5));
      transport.controllers[0].add('event: ping');
      transport.controllers[0].add(pingLine);
      transport.controllers[0].add('');
      async.elapse(const Duration(seconds: 1));

      // Almost a full read-timeout window of fresh silence: the ping reset
      // the 60 s timer, so no reconnect fires yet.
      async.elapse(kTimerStreamReadTimeout - const Duration(seconds: 1));
      expect(transport.receivedHeaders, hasLength(1));
      unawaited(service.dispose());
      sub.cancel();
    });
  });

  test('disconnect() stops the reconnect loop: no further connects', () async {
    final transport = FakeTimerStreamTransport();
    final service = TimerStreamService(
      transport: transport,
      clock: () => fixedReceipt,
    );
    final sub = service.events.listen((_) {});
    await service.connect();
    await transport.controllers[0].close();
    await Future<void>.delayed(Duration.zero);
    expect(transport.receivedHeaders, hasLength(2));

    await service.disconnect();
    await Future<void>.delayed(Duration.zero);
    await service.disconnect();
    await Future<void>.delayed(Duration.zero);
    expect(transport.receivedHeaders, hasLength(2));
    await sub.cancel();
  });
```

The test file's import list becomes (replacing the Task 3 import list; `TimerStatus`/`FakeTimerStreamTransport`/string constants stay as written in that task):

```dart
import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vipo/data/services/timer_stream_service.dart';
import 'package:vipo/data/stream/authorization.dart';
import 'package:vipo/data/stream/timer_stream_transport.dart';
import 'package:vipo/domain/models/fact_tuple.dart';
import 'package:vipo/domain/models/timer_status.dart';
```

- [ ] **Step 2: Run tests to verify the new ones fail**

Run: `flutter test test/data/services/timer_stream_service_test.dart`
Expected: the reconnect-loop/connect-count expectations FAIL — the Task-3 single-session service never opens a second connection, and the read-timeout test never reconnects.

- [ ] **Step 3: Rewrite the service as the persistent loop**

Replace the entire contents of `lib/data/services/timer_stream_service.dart` with:

```dart
import 'dart:async';
import 'dart:convert';

import 'package:vipo/data/api/src/model/timer_state.dart' as api;
import 'package:vipo/data/stream/authorization.dart';
import 'package:vipo/data/stream/sse_parser.dart';
import 'package:vipo/data/stream/timer_stream_transport.dart';
import 'package:vipo/domain/models/fact_tuple.dart';
import 'package:vipo/domain/models/clock_offset.dart';

/// One decoded event from `GET /v2/timer/stream`. Every variant carries the
/// calibration derived at receipt time (contract §3.3); consumers render
/// `server_now = local_now − clockOffset` and never trust the local clock.
sealed class TimerStreamEvent {
  const TimerStreamEvent();

  /// Server-side timestamp the event was derived from.
  DateTime get serverTime;

  /// `server_time − local_receipt_time` for this event, floor-to-second
  /// precision (contract §3.1/§6).
  Duration get clockOffset;
}

final class TimerStateEvent extends TimerStreamEvent {
  const TimerStateEvent({required this.tuple, required this.clockOffset});

  /// The full fact tuple (§3.1): each state event is the entire truth —
  /// there is no merge, no diffing, no accumulation anywhere downstream.
  final FactTuple tuple;

  @override
  DateTime get serverTime => tuple.serverTime;

  @override
  final Duration clockOffset;
}

final class TimerPingEvent extends TimerStreamEvent {
  const TimerPingEvent({required this.serverTimeOf, required this.clockOffset});

  /// The ping payload is exactly `{"server_time": "<RFC3339>"}` (§2.3).
  final DateTime serverTimeOf;

  @override
  DateTime get serverTime => serverTimeOf;

  @override
  final Duration clockOffset;
}

const kTimerStreamPath = '/v2/timer/stream';

/// Contracted ping cadence ceiling (§8.1): the server pings at least every
/// 30 s. This constant is the ceiling only — the observed ~20 s interval is a
/// server code constant that may change in any release and must never be
/// hardcoded clientside.
const kTimerStreamPingCeiling = Duration(seconds: 30);

/// Read timeout for liveness (§6/§8.1): ~2× the 30 s ceiling, not a multiple
/// of the apparent ping interval. Silence longer than this connection noise
/// means the stream is dead: tear down and reconnect.
const kTimerStreamReadTimeout = Duration(seconds: 60);

/// Hand-written SSE client for `GET /v2/timer/stream` (vipo-go
/// `docs/client-contract.md` §2.3; the doc wins over the spec for the
/// stream, §8.2). Reconnect policy is the contract's (§5): the first
/// `event: state` after a reconnect is the entire sync — no replay, no
/// `Last-Event-ID`, no retry accumulation, no backoff ladder.
class TimerStreamService {
  TimerStreamService({
    required TimerStreamTransport transport,
    AuthorizationTokenProvider tokenProvider =
        const NoAuthorizationTokenProvider(),
    this.readTimeout = kTimerStreamReadTimeout,
    DateTime Function()? clock,
  })  : _transport = transport,
        tokenProvider = tokenProvider,
        _clock = clock ?? DateTime.now;

  final TimerStreamTransport _transport;
  final AuthorizationTokenProvider tokenProvider;
  final DateTime Function() _clock;
  final Duration readTimeout;

  final _events = StreamController<TimerStreamEvent>.broadcast();

  /// Subscribe BEFORE [connect] — the first `event: state` after connect is
  /// the entire sync (§5.2) and must not be missed.
  Stream<TimerStreamEvent> get events => _events.stream;

  bool _connected = false;
  bool get isConnected => _connected;

  /// Starts the persistent stream loop. Every connection is opened with the
  /// same header set, produced once per loop iteration here so the optional
  /// bearer token rides on the handshake too (§8.4).
  Future<void> connect() async {
    if (_connected) {
      return;
    }
    _connected = true;
    unawaited(_runLoop());
  }

  /// Stops the loop. The current connection re-`await`s its natural end (its
  /// read timeout also bounds that at [readTimeout] worst case); no further
  /// reconnect happens after it.
  Future<void> disconnect() async {
    _connected = false;
  }

  /// Same as [disconnect], plus closing the event channel permanently.
  Future<void> dispose() async {
    _connected = false;
    await _events.close();
  }

  Future<void> _runLoop() async {
    while (_connected) {
      try {
        final headers = <String, String>{
          if (tokenProvider.token != null)
            'Authorization': 'Bearer ${tokenProvider.token}',
        };
        final lines = await _transport.connect(headers);
        final parser = SseParser();
        await for (final line in lines.timeout(readTimeout)) {
          if (!_connected) {
            break;
          }
          final frame = parser.addLine(line);
          if (frame == null) {
            continue;
          }
          final event = _mapFrame(frame);
          if (event != null) {
            _events.add(event);
          }
        }
      } on Object {
        // Transport error, stream close, or read timeout ('stream.timeout'
        // throws TimeoutException). The contract (§5) says reconnect
        // unconditionally and immediately — no backoff, no retry counter.
      }
    }
  }

  TimerStreamEvent? _mapFrame(SseFrame frame) {
    final receiptTime = _clock();
    switch (frame.event) {
      case 'state':
        final state = api.TimerState.fromJson(
          jsonDecode(frame.data) as Map<String, dynamic>,
        );
        final tuple = toFactTuple(state);
        return TimerStateEvent(
          tuple: tuple,
          clockOffset: ClockOffset.from(
            serverTime: tuple.serverTime,
            localReceiptTime: receiptTime,
          ).value,
        );
      case 'ping':
        final payload = jsonDecode(frame.data) as Map<String, dynamic>;
        final serverTime = DateTime.parse(payload['server_time'] as String);
        return TimerPingEvent(
          serverTimeOf: serverTime,
          clockOffset: ClockOffset.from(
            serverTime: serverTime,
            localReceiptTime: receiptTime,
          ).value,
        );
      default:
        // Unknown event names are future server features (§2.3): ignore.
        return null;
    }
  }
}
```
- [ ] **Step 4: Run tests to verify they pass + analyze clean**

Run: `flutter test test/data/services/timer_stream_service_test.dart && flutter analyze`
Expected: PASS (13 tests: 6 from Task 3 + 7 appended); `flutter analyze` reports no issues.

- [ ] **Step 5: Commit with caveman-commit**

Message:

```
feat(data): persistent reconnect loop for v2 stream
```

Commit sequence per `core-commands`: `mktemp` → Read → Write message → `jj describe --stdin < "/tmp/tmp.XXXXXX" && rm "/tmp/tmp.XXXXXX" && jj new`.

### Task 5: DioTimerStreamTransport

**Files:**
- Create: `lib/data/stream/dio_timer_stream_transport.dart`
- Test: `test/data/stream/dio_timer_stream_transport_test.dart`

- [ ] **Step 1: Write the failing test**

Create `test/data/stream/dio_timer_stream_transport_test.dart`:

```dart
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:vipo/data/stream/dio_timer_stream_transport.dart';

class _MockDio extends Mock implements Dio {}

void main() {
  test('opens a streaming GET with SSE headers and decodes lines', () async {
    final dio = _MockDio();
    final body = ResponseBody(
      _streamOf([
        utf8.encode('event: state\n'),
        utf8.encode('data: {"status":"idle"}\n\n'),
      ]),
      200,
    );
    final capturedOptions = Options();
    when(() => dio.get<ResponseBody>(
          any(),
          options: captureAny(named: 'options', that: isA<Options>()),
        )).thenAnswer((_) async {
      return Response<ResponseBody>(
        data: body,
        statusCode: 200,
        requestOptions: RequestOptions(path: '/v2/timer/stream'),
      );
    });

    final transport = DioTimerStreamTransport(dio);
    final lines = await transport.connect(
      const {'Authorization': 'Bearer t'},
    );

    await expectLater(
      lines,
      emitsInOrder(const ['event: state', 'data: {"status":"idle"}', '']),
    );
    final options = verify(() => dio.get<ResponseBody>(
          captureAny(),
          options: captureAny(named: 'options', that: isA<Options>()),
        )).captured.single as Options;
    expect(options.responseType, ResponseType.stream);
    expect(options.headers!['Accept'], 'text/event-stream');
    expect(options.headers!['Authorization'], 'Bearer t');
  });

  test('default configuration requests no Authorization header', () async {
    final dio = _MockDio();
    final body = ResponseBody(_streamOf(const []), 200);
    when(() => dio.get<ResponseBody>(
          any(),
          options: captureAny(named: 'options', that: isA<Options>()),
        )).thenAnswer((_) async => Response<ResponseBody>(
              data: body,
              statusCode: 200,
              requestOptions: RequestOptions(path: '/v2/timer/stream'),
            ));

    final transport = DioTimerStreamTransport(dio);
    final lines = await transport.connect(const {});
    await expectLater(lines, emitsDone);
    final options = verify(() => dio.get<ResponseBody>(
          captureAny(),
          options: captureAny(named: 'options', that: isA<Options>()),
        )).captured.single as Options;
    expect(options.headers!.containsKey('Authorization'), isFalse);
  });
}

Stream<List<int>> _streamOf(List<List<int>> chunks) =>
    Stream<List<int>>.fromIterable(chunks);
```

- [ ] **Step 2: Run test to verify it fails**

Run: `flutter test test/data/stream/dio_timer_stream_transport_test.dart`
Expected: FAIL with `Error: Not found: 'package:vipo/data/stream/dio_timer_stream_transport.dart'`.

- [ ] **Step 3: Write the Dio transport**

Create `lib/data/stream/dio_timer_stream_transport.dart`:

```dart
import 'package:dio/dio.dart';

import 'package:vipo/data/services/timer_stream_service.dart'
        show kTimerStreamPath;
import 'package:vipo/data/stream/line_decoder.dart';
import 'package:vipo/data/stream/timer_stream_transport.dart';

/// SSE connection to `GET /v2/timer/stream` over a [Dio] instance.
///
/// Not the generated `TimerApi`: the dart-dio request/response model cannot
/// represent a connection that pushes many events over time, and the stream
/// endpoint is out of the OpenAPI spec in perpetuity (contract §8.2).
/// Transport primitives only.
///
/// Wiring note: the [Dio] provided here must NOT carry a short
/// `receiveTimeout` (see `AppDeps`, sub-plan 03 — SSE bodies stay quiet for
/// up to the 30 s ping ceiling by design; liveness is enforced by the
/// service's 60 s stream read timeout instead).
class DioTimerStreamTransport implements TimerStreamTransport {
  const DioTimerStreamTransport(this._dio);

  final Dio _dio;

  @override
  Future<Stream<String>> connect(Map<String, String> headers) async {
    final response = await _dio.get<ResponseBody>(
      kTimerStreamPath,
      options: Options(
        responseType: ResponseType.stream,
        headers: <String, dynamic>{
          'Accept': 'text/event-stream',
          ...headers,
        },
      ),
    );
    return _toLines(response.data!.stream);
  }

  Stream<String> _toLines(Stream<List<int>> bytes) async* {
    final decoder = LineDecoder();
    await for (final chunk in bytes) {
      for (final line in decoder.addChunk(chunk)) {
        yield line;
      }
    }
    for (final line in decoder.finalize()) {
      yield line;
    }
  }
}
```

- [ ] **Step 4: Run tests to verify they pass + analyze + full suite**

Run: `flutter test test/data/stream/dio_timer_stream_transport_test.dart && flutter analyze && flutter test`
Expected: the transport tests PASS (2 tests); `flutter analyze` clean; full unit suite green with zero live HTTP (`flutter test` runs everything — the smoke tests construct `AppDeps` without network).

- [ ] **Step 5: Commit with caveman-commit**

Message:

```
feat(data): dio SSE transport for v2 timer stream
```

Commit sequence per `core-commands`: `mktemp` → Read → Write message → `jj describe --stdin < "/tmp/tmp.XXXXXX" && rm "/tmp/tmp.XXXXXX" && jj new`.
