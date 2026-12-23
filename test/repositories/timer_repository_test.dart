import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:vipo/data/services/timer_service.dart';
import 'package:vipo/data/services/timer_stream_service.dart';
import 'package:vipo/data/stream/timer_stream_transport.dart';
import 'package:vipo/domain/models/fact_tuple.dart';
import 'package:vipo/domain/models/timer_status.dart';
import 'package:vipo/repositories/timer_repository.dart';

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

class _MockTimerService extends Mock implements TimerService {}

const runningStateLine =
    'data: {"status":"running","duration_ms":1200000,"pauses":[],'
    '"server_time":"2026-12-22T10:00:00Z"}';
const idleStateLine =
    'data: {"status":"idle","duration_ms":0,"pauses":[],'
    '"server_time":"2026-12-22T10:00:00Z"}';

final runningTuple = FactTuple(
  status: TimerStatus.running,
  durationMs: 1200000,
  pauses: const [],
  serverTime: DateTime.parse('2026-12-22T10:00:00Z'),
);

final idleTuple = FactTuple(
  status: TimerStatus.idle,
  durationMs: 0,
  pauses: const [],
  serverTime: DateTime.parse('2026-12-22T10:01:15Z'),
);

Future<void> settle() async {
  await Future<void>.delayed(Duration.zero);
}

void main() {
  test('start() connects the stream; state events yield stream-origin updates',
      () async {
    final transport = FakeTimerStreamTransport();
    final streamService = TimerStreamService(
      transport: transport,
      clock: () => DateTime.parse('2026-12-22T10:00:00Z'),
    );
    final repository = TimerRepository(
      streamService: streamService,
      timerService: _MockTimerService(),
    );
    final updates = <TimerRepositoryEvent>[];
    final sub = repository.events.listen(updates.add);

    repository.start();
    await settle();
    transport.controllers.single.add('event: state');
    transport.controllers.single.add(runningStateLine);
    transport.controllers.single.add('');
    await settle();
    await sub.cancel();

    expect(updates, hasLength(1));
    final update = updates.single as TimerFactUpdate;
    expect(update.tuple, runningTuple);
    expect(update.origin, TimerUpdateOrigin.stream);
    expect(repository.latestTuple, runningTuple);
    expect(repository.latestClockOffset, Duration.zero);

    await repository.stop();
  });

  test('ping refreshes calibration and the staleness clock, keeps the tuple',
      () async {
    final transport = FakeTimerStreamTransport();
    final streamService = TimerStreamService(
      transport: transport,
      clock: () => DateTime.parse('2026-12-22T10:00:00Z'),
    );
    final repository = TimerRepository(
      streamService: streamService,
      timerService: _MockTimerService(),
    );
    final updates = <TimerRepositoryEvent>[];
    final sub = repository.events.listen(updates.add);

    repository.start();
    await settle();
    transport.controllers.single.add('event: state');
    transport.controllers.single.add(runningStateLine);
    transport.controllers.single.add('');
    transport.controllers.single.add('event: ping');
    transport.controllers.single
        .add('data: {"server_time":"2026-12-22T10:00:20Z"}');
    transport.controllers.single.add('');
    await settle();
    await sub.cancel();

    expect(updates, hasLength(1));
    expect(updates.single, isA<TimerFactUpdate>());
    expect(repository.latestTuple, runningTuple);
    // The latest calibration is the ping's (same receipt, later server time).
    expect(repository.latestClockOffset, const Duration(seconds: 20));

    await repository.stop();
  });

  test('silence beyond the staleness threshold while running polls '
      'GET /v2/timer/state (contract §8.1 MUST clause)', () async {
    final transport = FakeTimerStreamTransport();
    final streamService = TimerStreamService(
      transport: transport,
      readTimeout: const Duration(milliseconds: 500),
      clock: DateTime.now,
    );
    final timerService = _MockTimerService();
    when(() => timerService.getTimerState())
        .thenAnswer((_) async => idleTuple);

    final repository = TimerRepository(
      streamService: streamService,
      timerService: timerService,
      stalenessCheckInterval: const Duration(milliseconds: 50),
      stalenessThreshold: const Duration(milliseconds: 200),
      clock: DateTime.now,
    );
    final updates = <TimerRepositoryEvent>[];
    final sub = repository.events.listen(updates.add);

    repository.start();
    await settle();
    transport.controllers.single.add('event: state');
    transport.controllers.single.add(runningStateLine);
    transport.controllers.single.add('');
    await settle();

    // Silence (no further stream events at all) past the threshold.
    await Future<void>.delayed(const Duration(milliseconds: 400));

    verify(() => timerService.getTimerState()).called(1);
    final poll = updates
        .whereType<TimerFactUpdate>()
        .firstWhere((u) => u.origin == TimerUpdateOrigin.stalenessPoll);
    expect(poll.tuple, idleTuple);
    await repository.stop();
    await sub.cancel();
    unawaited(streamService.dispose());
  });

  test('idle is exempt from the staleness rule (no poll ever)', () async {
    final transport = FakeTimerStreamTransport();
    final streamService = TimerStreamService(
      transport: transport,
      readTimeout: const Duration(milliseconds: 500),
      clock: DateTime.now,
    );
    final timerService = _MockTimerService();

    final repository = TimerRepository(
      streamService: streamService,
      timerService: timerService,
      stalenessCheckInterval: const Duration(milliseconds: 50),
      stalenessThreshold: const Duration(milliseconds: 200),
      clock: DateTime.now,
    );
    repository.start();
    await settle();
    transport.controllers.single.add('event: state');
    transport.controllers.single.add(idleStateLine);
    transport.controllers.single.add('');

    await Future<void>.delayed(const Duration(milliseconds: 400));

    verifyNever(() => timerService.getTimerState());
    await repository.stop();
    unawaited(streamService.dispose());
  });

  test('a ping inside the threshold resets the staleness clock — no poll',
      () async {
    final transport = FakeTimerStreamTransport();
    final streamService = TimerStreamService(
      transport: transport,
      readTimeout: const Duration(milliseconds: 500),
      clock: DateTime.now,
    );
    final timerService = _MockTimerService();

    final repository = TimerRepository(
      streamService: streamService,
      timerService: timerService,
      stalenessCheckInterval: const Duration(milliseconds: 50),
      stalenessThreshold: const Duration(milliseconds: 200),
      clock: DateTime.now,
    );
    repository.start();
    await settle();
    transport.controllers.single.add('event: state');
    transport.controllers.single.add(runningStateLine);
    transport.controllers.single.add('');

    await Future<void>.delayed(const Duration(milliseconds: 100));
    transport.controllers.single.add('event: ping');
    transport.controllers.single
        .add('data: {"server_time":"2026-12-22T10:00:59Z"}');
    transport.controllers.single.add('');

    // Past both the original and total threshold windows.
    await Future<void>.delayed(const Duration(milliseconds: 150));

    verifyNever(() => timerService.getTimerState());
    await repository.stop();
    unawaited(streamService.dispose());
  });

  test('poll failure is normalized into TimerSyncFailureEvent, never thrown',
      () async {
    final transport = FakeTimerStreamTransport();
    final streamService = TimerStreamService(
      transport: transport,
      readTimeout: const Duration(milliseconds: 500),
      clock: DateTime.now,
    );
    final timerService = _MockTimerService();
    when(() => timerService.getTimerState()).thenThrow(
      DioException(
        requestOptions: RequestOptions(path: '/v2/timer/state'),
        type: DioExceptionType.badResponse,
      ),
    );

    final repository = TimerRepository(
      streamService: streamService,
      timerService: timerService,
      stalenessCheckInterval: const Duration(milliseconds: 50),
      stalenessThreshold: const Duration(milliseconds: 200),
      clock: DateTime.now,
    );
    final events = <TimerRepositoryEvent>[];
    final sub = repository.events.listen(events.add);

    repository.start();
    await settle();
    transport.controllers.single.add('event: state');
    transport.controllers.single.add(runningStateLine);
    transport.controllers.single.add('');

    await Future<void>.delayed(const Duration(milliseconds: 400));

    expect(events.whereType<TimerSyncFailureEvent>(), isNotEmpty);
    // The failure path surfaces the event instead of throwing and never
    // throws out to the caller.
    verify(() => timerService.getTimerState()).called(greaterThan(0));
    // The failed poll never replaced the last good tuple.
    expect(repository.latestTuple, runningTuple);
    await repository.stop();
    await sub.cancel();
    unawaited(streamService.dispose());
  });

  test('stop() halts the periodic staleness check', () async {
    final transport = FakeTimerStreamTransport();
    final streamService = TimerStreamService(
      transport: transport,
      readTimeout: const Duration(milliseconds: 5000),
      clock: DateTime.now,
    );
    final timerService = _MockTimerService();
    var pollCount = 0;
    when(() => timerService.getTimerState()).thenAnswer((_) async {
      pollCount += 1;
      return runningTuple;
    });

    final repository = TimerRepository(
      streamService: streamService,
      timerService: timerService,
      stalenessCheckInterval: const Duration(milliseconds: 50),
      stalenessThreshold: const Duration(milliseconds: 200),
      clock: DateTime.now,
    );
    repository.start();
    await settle();
    transport.controllers.single.add('event: state');
    transport.controllers.single.add(runningStateLine);
    transport.controllers.single.add('');

    await Future<void>.delayed(const Duration(milliseconds: 400));
    final pollsBeforeStop = pollCount;
    expect(pollsBeforeStop, greaterThan(0));

    await repository.stop();
    await Future<void>.delayed(const Duration(milliseconds: 200));

    expect(pollCount, pollsBeforeStop);
    unawaited(streamService.dispose());
  });
}
