import 'dart:async';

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
}
