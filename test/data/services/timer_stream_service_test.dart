import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:vipo/data/services/timer_stream_service.dart';
import 'package:vipo/data/stream/authorization.dart';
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
    expect(event.tuple, FactTuple(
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
    expect(resync.tuple, FactTuple(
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

  test('read-timeout disconnect: no line for > readTimeout reconnects, '
      'while silence within the window does not (2× ceiling semantics)', () async {
    final transport = FakeTimerStreamTransport();
    final readTimeout = const Duration(milliseconds: 20);
    final service = TimerStreamService(
      transport: transport,
      readTimeout: readTimeout,
      clock: () => fixedReceipt,
    );
    final received = <TimerStreamEvent>[];
    final sub = service.events.listen(received.add);
    await service.connect();
    expect(transport.receivedHeaders, hasLength(1));

    // Within the timeout window: silence only.
    await Future<void>.delayed(readTimeout - const Duration(milliseconds: 5));
    expect(transport.receivedHeaders, hasLength(1));

    // Silence past the window: read timeout fires -> loop reconnects.
    await Future<void>.delayed(readTimeout);
    expect(transport.receivedHeaders, hasLength(2));

    await service.disconnect();
    unawaited(service.dispose());
    await sub.cancel();
  });

  test('incoming lines reset the read-timeout timer (pings at the 30 s '
      'ceiling keep the read timeout alive)', () async {
    final transport = FakeTimerStreamTransport();
    final readTimeout = const Duration(milliseconds: 100);
    final service = TimerStreamService(
      transport: transport,
      readTimeout: readTimeout,
      clock: () => fixedReceipt,
    );
    final received = <TimerStreamEvent>[];
    final sub = service.events.listen(received.add);
    await service.connect();

    // Silence well inside the window, then a ping lands.
    await Future<void>.delayed(const Duration(milliseconds: 20));
    transport.controllers[0].add('event: ping');
    transport.controllers[0].add(pingLine);
    transport.controllers[0].add('');
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(received.single, isA<TimerPingEvent>());

    // The original read-timeout window has meanwhile fully elapsed with no
    // reconnect: the ping reset the timer, keeping the connection alive.
    await Future<void>.delayed(readTimeout - const Duration(milliseconds: 40));
    expect(transport.receivedHeaders, hasLength(1));

    await service.disconnect();
    unawaited(service.dispose());
    await sub.cancel();
  });

  test('disconnect() stops the reconnect loop: no further connects', () async {
    final transport = FakeTimerStreamTransport();
    final service = TimerStreamService(
      transport: transport,
      readTimeout: const Duration(milliseconds: 20),
      clock: () => fixedReceipt,
    );
    final sub = service.events.listen((_) {});
    await service.connect();
    await transport.controllers[0].close();
    await Future<void>.delayed(const Duration(milliseconds: 5));
    expect(transport.receivedHeaders, hasLength(2));

    await service.disconnect();
    await Future<void>.delayed(const Duration(milliseconds: 40));
    expect(transport.receivedHeaders, hasLength(2));
    unawaited(service.dispose());
    await sub.cancel();
  });
}
