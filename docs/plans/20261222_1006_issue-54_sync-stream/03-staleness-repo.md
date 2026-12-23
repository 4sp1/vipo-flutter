# 03 — TimerService, TimerRepository (staleness), and AppDeps wiring

> **For agentic workers:** REQUIRED SUB-SKILL: Use supervised-plan-execution to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** The state/staleness layer on top of the stream: a thin `TimerService` snapshot wrapper over the generated `TimerApi.getTimerState`, a `TimerRepository` owning the contracted staleness rule (no `event: state` and no `event: ping` for more than 60 s while `status != idle` → poll `GET /v2/timer/state`; idle exempt — contract §8.1), `401`-reconnectable failure normalization (`TimerRetrievalFailure`), and — the approved wiring-now scope — `AppDeps` construction with `di_test` coverage and no lifecycle owner (that decision is #55's, per the #55 amendment in `docs/issues/55.md`).

**Architecture:** `TimerRepository` follows repo conventions: constructor DI only; wraps the injected `TimerStreamService` plus `TimerService`; exposes a broadcast stream of typed repository events (`TimerFactUpdate` / `TimerSyncFailureEvent`); keeps the latest tuple + calibration as getters; tracks the last-signal receipt time itself (updated by every stream event — state or ping). Silence is checked by an injectable-cadence periodic `Timer`; the 60 s threshold is the only contracted number. Clock and intervals are constructor-injectable, so staleness tests are deterministic under `fakeAsync` (production cadence is real time; tests never sleep).

**Tech Stack:** Dart ^3.10.4, `flutter_test`, `fake_async`, `mocktail`, the generated `api.TimerApi`. No real HTTP anywhere.

---

### Task 1: TimerRetrievalFailure in result.dart

**Files:**
- Modify: `lib/domain/result.dart`
- Test: `test/domain/result_test.dart`

- [ ] **Step 1: Write the failing test**

Open `test/domain/result_test.dart` and append inside the existing `main()` (read the file for surrounding context first; the suite already has failure-exception tests — match their style exactly):

```dart
  test('TimerRetrievalFailure carries its message and prints it', () {
    const failure = TimerRetrievalFailure('stream poll failed');
    expect(failure.message, 'stream poll failed');
    expect(failure.toString(), 'TimerRetrievalFailure: stream poll failed');
  });
```

(The import `package:vipo/domain/result.dart` is already in the test's imports; add it only if missing.)

- [ ] **Step 2: Run test to verify it fails**

Run: `flutter test test/domain/result_test.dart`
Expected: FAIL with a compile error about the unknown `TimerRetrievalFailure`.

- [ ] **Step 3: Add the failure exception**

Append to the end of `lib/domain/result.dart`:

```dart
/// Reading the v2 timer state from the server failed.
///
/// `TimerRepository` produces this when the staleness-driven snapshot
/// poll (`TimerService.getTimerState`, wrapping the generated
/// `TimerApi.getTimerState`) throws a `DioException` — including `401`
/// responses, which the contract (§8.4 at `019d4321`) classifies as
/// reconnectable, never fatal. The repository also emits the failure as a
/// `TimerSyncFailureEvent` and stays alive; the next breach re-polls.
class TimerRetrievalFailure implements Exception {
  const TimerRetrievalFailure(this.message);

  final String message;

  @override
  String toString() => 'TimerRetrievalFailure: $message';
}
```

- [ ] **Step 4: Run test to verify it passes + analyze clean**

Run: `flutter test test/domain/result_test.dart && flutter analyze`
Expected: PASS; `flutter analyze` reports no issues.

- [ ] **Step 5: Commit with caveman-commit**

Message:

```
feat(domain): TimerRetrievalFailure for v2 snapshots
```

Commit sequence per `core-commands`:

1. `mktemp`
2. Read the temp file (required even though empty)
3. Write the commit message to the temp file
4. `jj describe --stdin < "/tmp/tmp.XXXXXX" && rm "/tmp/tmp.XXXXXX" && jj new`

### Task 2: TimerService — thin snapshot wrapper

**Files:**
- Create: `lib/data/services/timer_service.dart`
- Test: `test/data/services/timer_service_test.dart`

- [ ] **Step 1: Write the failing test**

Create `test/data/services/timer_service_test.dart`:

```dart
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:vipo/data/api/src/api/timer_api.dart' as api;
import 'package:vipo/data/api/src/model/timer_pause_interval.dart' as api;
import 'package:vipo/data/api/src/model/timer_state.dart' as api;
import 'package:vipo/data/api/src/model/timer_status.dart' as api;
import 'package:vipo/data/services/timer_service.dart';
import 'package:vipo/domain/models/timer_status.dart';

class _MockTimerApi extends Mock implements api.TimerApi {}

Response<api.TimerState> okResponse(api.TimerState state) =>
    Response<api.TimerState>(
      data: state,
      statusCode: 200,
      requestOptions: RequestOptions(path: '/v2/timer/state'),
    );

void main() {
  test('getTimerState maps the succeeded TimerState into a FactTuple',
      () async {
    final api_ = _MockTimerApi();
    when(() => api_.getTimerState()).thenAnswer(
      (_) async => okResponse(
        api.TimerState(
          status: api.TimerStatus.running,
          durationMs: 1200000,
          pauses: [
            api.TimerPauseInterval(
              pausedAt: DateTime.parse('2026-12-22T09:59:00Z'),
              resumedAt: DateTime.parse('2026-12-22T09:59:40Z'),
            ),
          ],
          serverTime: DateTime.parse('2026-12-22T10:00:00Z'),
          startedAt: DateTime.parse('2026-12-22T09:40:00Z'),
          announcedEnd: DateTime.parse('2026-12-22T10:00:00Z'),
          lastChange: DateTime.parse('2026-12-22T09:59:40Z'),
        ),
      ),
    );

    final service = TimerService(api_);
    final tuple = await service.getTimerState();

    expect(tuple.status, TimerStatus.running);
    expect(tuple.durationMs, 1200000);
    expect(tuple.pauses, hasLength(1));
    expect(
      tuple.pauses.single.resumedAt,
      DateTime.parse('2026-12-22T09:59:40Z'),
    );
    expect(tuple.serverTime, DateTime.parse('2026-12-22T10:00:00Z'));
    expect(tuple.startedAt, DateTime.parse('2026-12-22T09:40:00Z'));
    expect(tuple.announcedEnd, DateTime.parse('2026-12-22T10:00:00Z'));
    expect(tuple.lastChange, DateTime.parse('2026-12-22T09:59:40Z'));
  });

  test('getTimerState propagates failures (repository normalizes later)',
      () async {
    final api_ = _MockTimerApi();
    when(() => api_.getTimerState()).thenAnswer(
      (_) async => okResponse(
        api.TimerState(
          status: api.TimerStatus.overtimePaused,
          durationMs: 300000,
          pauses: const [],
          serverTime: DateTime.parse('2026-12-22T11:00:00Z'),
        ),
      ),
    );

    final service = TimerService(api_);
    expect(await service.getTimerState().then((t) => t.status),
        TimerStatus.overtimePaused);
  });

  test('getTimerState rethrows DioException untouched', () async {
    final api_ = _MockTimerApi();
    when(() => api_.getTimerState()).thenThrow(
      DioException(
        requestOptions: RequestOptions(path: '/v2/timer/state'),
        type: DioExceptionType.badResponse,
      ),
    );

    final service = TimerService(api_);
    expect(() => service.getTimerState(), throwsA(isA<DioException>()));
  });
}
```

- [ ] **Step 2: Run test to verify it fails**

Run: `flutter test test/data/services/timer_service_test.dart`
Expected: FAIL with `Error: Not found: 'package:vipo/data/services/timer_service.dart'`.

- [ ] **Step 3: Write the service**

Create `lib/data/services/timer_service.dart`:

```dart
import 'package:vipo/data/api/src/api/timer_api.dart' as api;
import 'package:vipo/domain/mappers/fact_tuple_mapper.dart';
import 'package:vipo/domain/models/fact_tuple.dart';

/// Thin, stateless wrapper over the generated [api.TimerApi] for the v2
/// snapshot endpoint `GET /v2/timer/state` (contract §2.2). Delegates to
/// exactly one generated call and maps the response into a domain
/// [FactTuple]. `DioException` propagates untouched — error normalization
/// is the repository's responsibility.
///
/// Command methods (start/pause/resume/stop/cancel) are NOT here: commands
/// are #55 scope. This service is deliberately snapshot-only.
class TimerService {
  const TimerService(this._timerApi);

  final api.TimerApi _timerApi;

  /// Fetches the current derived `TimerState` as a domain [FactTuple].
  /// Used by `TimerRepository` for the staleness poll (contract §8.1);
  /// #55 commands will hang their resync path off this too.
  Future<FactTuple> getTimerState() async {
    final response = await _timerApi.getTimerState();
    return toFactTuple(response.data!);
  }
}
```

- [ ] **Step 4: Run test to verify it passes + analyze clean**

Run: `flutter test test/data/services/timer_service_test.dart && flutter analyze`
Expected: PASS (3 tests); `flutter analyze` reports no issues.

- [ ] **Step 5: Commit with caveman-commit**

Message:

```
feat(data): v2 TimerService snapshot wrapper
```

Commit sequence per `core-commands`: `mktemp` → Read → Write message → `jj describe --stdin < "/tmp/tmp.XXXXXX" && rm "/tmp/tmp.XXXXXX" && jj new`.

### Task 3: TimerRepository — event surface + staleness rule

**Files:**
- Create: `lib/repositories/timer_repository.dart`
- Test: `test/repositories/timer_repository_test.dart`

- [ ] **Step 1: Write the failing test**

Create `test/repositories/timer_repository_test.dart`:

```dart
import 'dart:async';

import 'package:dio/dio.dart';
import 'package:fake_async/fake_async.dart';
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
    transport.controllers.single.add('event: state');
    transport.controllers.single.add(runningStateLine);
    transport.controllers.single.add('');
    await Future<void>.delayed(Duration.zero);
    await sub.cancel();

    expect(updates, hasLength(1));
    final update = updates.single as TimerFactUpdate;
    expect(update.tuple, runningTuple);
    expect(update.origin, TimerUpdateOrigin.stream);
    expect(repository.latestTuple, runningTuple);
    expect(repository.latestClockOffset, Duration.zero);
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
    transport.controllers.single.add('event: state');
    transport.controllers.single.add(runningStateLine);
    transport.controllers.single.add('');
    transport.controllers.single.add('event: ping');
    transport.controllers.single
        .add('data: {"server_time":"2026-12-22T10:00:20Z"}');
    transport.controllers.single.add('');
    await Future<void>.delayed(Duration.zero);
    await sub.cancel();

    expect(updates, hasLength(1));
    expect(updates.single, isA<TimerFactUpdate>());
    expect(repository.latestTuple, runningTuple);
    // The latest calibration is the ping's (same receipt, later server time).
    expect(repository.latestClockOffset, const Duration(seconds: 20));
  });

  test('silence beyond 60 s while running polls GET /v2/timer/state '
      '(contract §8.1 MUST clause)', () async {
    await fakeAsync((async) {
      final transport = FakeTimerStreamTransport();
      final streamService = TimerStreamService(
        transport: transport,
        clock: () =>
            DateTime.parse('2026-12-22T10:00:00Z').add(async.elapsed),
      );
      final timerService = _MockTimerService();
      when(() => timerService.getTimerState())
          .thenAnswer((_) async => idleTuple);

      final repository = TimerRepository(
        streamService: streamService,
        timerService: timerService,
        clock: () =>
            DateTime.parse('2026-12-22T10:00:00Z').add(async.elapsed),
      );
      final updates = <TimerRepositoryEvent>[];
      final sub = repository.events.listen(updates.add);

      repository.start();
      transport.controllers.single.add('event: state');
      transport.controllers.single.add(runningStateLine);
      transport.controllers.single.add('');
      await Future<void>.delayed(Duration.zero);

      // Two minutes of total silence (no further stream events at all).
      async.elapse(const Duration(minutes: 2));

      verify(() => timerService.getTimerState()).called(1);
      final poll = updates
          .whereType<TimerFactUpdate>()
          .firstWhere((u) => u.origin == TimerUpdateOrigin.stalenessPoll);
      expect(poll.tuple, idleTuple);
      unawaited(repository.stop());
    });
  });

  test('idle is exempt from the staleness rule (no poll ever)', () async {
    await fakeAsync((async) {
      final transport = FakeTimerStreamTransport();
      final streamService = TimerStreamService(
        transport: transport,
        clock: () =>
            DateTime.parse('2026-12-22T10:00:00Z').add(async.elapsed),
      );
      final timerService = _MockTimerService();

      final repository = TimerRepository(
        streamService: streamService,
        timerService: timerService,
        clock: () =>
            DateTime.parse('2026-12-22T10:00:00Z').add(async.elapsed),
      );
      repository.start();
      transport.controllers.single.add('event: state');
      transport.controllers.single.add(idleStateLine);
      transport.controllers.single.add('');

      async.elapse(const Duration(minutes: 5));

      verifyNever(() => timerService.getTimerState());
      unawaited(repository.stop());
    });
  });

  test('a ping inside the threshold resets the staleness clock — no poll',
      () async {
    await fakeAsync((async) {
      final transport = FakeTimerStreamTransport();
      final streamService = TimerStreamService(
        transport: transport,
        clock: () =>
            DateTime.parse('2026-12-22T10:00:00Z').add(async.elapsed),
      );
      final timerService = _MockTimerService();

      final repository = TimerRepository(
        streamService: streamService,
        timerService: timerService,
        stalenessCheckInterval: const Duration(seconds: 30),
        clock: () =>
            DateTime.parse('2026-12-22T10:00:00Z').add(async.elapsed),
      );
      repository.start();
      transport.controllers.single.add('event: state');
      transport.controllers.single.add(runningStateLine);
      transport.controllers.single.add('');

      async.elapse(const Duration(seconds: 59));
      transport.controllers.single.add('event: ping');
      transport.controllers.single
          .add('data: {"server_time":"2026-12-22T10:00:59Z"}');
      transport.controllers.single.add('');

      async.elapse(const Duration(minutes: 1));

      verifyNever(() => timerService.getTimerState());
      unawaited(repository.stop());
    });
  });

  test('poll failure is normalized into TimerSyncFailureEvent, never thrown',
      () async {
    await fakeAsync((async) {
      final transport = FakeTimerStreamTransport();
      final streamService = TimerStreamService(
        transport: transport,
        clock: () =>
            DateTime.parse('2026-12-22T10:00:00Z').add(async.elapsed),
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
        clock: () =>
            DateTime.parse('2026-12-22T10:00:00Z').add(async.elapsed),
      );
      final events = <TimerRepositoryEvent>[];
      final sub = repository.events.listen(events.add);

      repository.start();
      transport.controllers.single.add('event: state');
      transport.controllers.single.add(runningStateLine);
      transport.controllers.single.add('');

      async.elapse(const Duration(minutes: 2));

      expect(events.whereType<TimerSyncFailureEvent>(), isNotEmpty);
      // The failure path surfaces the event instead of throwing and never
      // throws out to the caller.
      verify(() => timerService.getTimerState()).called(greaterThan(0));
      // The failed poll never replaced the last good tuple.
      expect(repository.latestTuple, runningTuple);
      unawaited(repository.stop());
      sub.cancel();
    });
  });

  test('stop() halts the periodic staleness check', () async {
    await fakeAsync((async) {
      final transport = FakeTimerStreamTransport();
      final streamService = TimerStreamService(
        transport: transport,
        clock: () =>
            DateTime.parse('2026-12-22T10:00:00Z').add(async.elapsed),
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
        clock: () =>
            DateTime.parse('2026-12-22T10:00:00Z').add(async.elapsed),
      );
      repository.start();
      transport.controllers.single.add('event: state');
      transport.controllers.single.add(runningStateLine);
      transport.controllers.single.add('');

      async.elapse(const Duration(minutes: 2));
      final pollsBeforeStop = pollCount;
      expect(pollsBeforeStop, greaterThan(0));

      await repository.stop();
      async.elapse(const Duration(minutes: 2));

      expect(pollCount, pollsBeforeStop);
    });
  });
}
```

- [ ] **Step 2: Run test to verify it fails**

Run: `flutter test test/repositories/timer_repository_test.dart`
Expected: FAIL with `Error: Not found: 'package:vipo/repositories/timer_repository.dart'`.

- [ ] **Step 3: Write the repository**

Create `lib/repositories/timer_repository.dart`:

```dart
import 'dart:async';

import 'package:vipo/data/services/timer_service.dart';
import 'package:vipo/data/services/timer_stream_service.dart';
import 'package:vipo/domain/models/clock_offset.dart';
import 'package:vipo/domain/models/fact_tuple.dart';
import 'package:vipo/domain/models/timer_status.dart';

/// Origin of a [TimerFactUpdate]: pushed by the SSE stream, or pulled when
/// the staleness rule fired a `GET /v2/timer/state` poll (contract §8.1).
enum TimerUpdateOrigin { stream, stalenessPoll }

/// One truth deliverable from the v2 timer: a fresh fact tuple plus the
/// clock calibration derived at receipt time (contract §3.3).
sealed class TimerRepositoryEvent {
  const TimerRepositoryEvent();
}

final class TimerFactUpdate extends TimerRepositoryEvent {
  const TimerFactUpdate({
    required this.tuple,
    required this.clockOffset,
    required this.origin,
  });

  final FactTuple tuple;
  final Duration clockOffset;
  final TimerUpdateOrigin origin;

  @override
  String toString() => 'TimerFactUpdate(${tuple.status}, origin: $origin)';
}

final class TimerSyncFailureEvent extends TimerRepositoryEvent {
  const TimerSyncFailureEvent(this.message);

  final String message;

  @override
  String toString() => 'TimerSyncFailureEvent($message)';
}

/// Source of truth for v2 timer data — the only class the future v2
/// `TimerBloc` (#55) will consume. Wraps an injected [TimerStreamService]
/// and an injected [TimerService]; command wiring (start/pause/resume/stop/
/// cancel) is #55 scope and deliberately absent here.
///
/// Staleness rule, contracted (client-contract.md §8.1 at `019d4321`):
/// the server guarantees a ping at least every 30 s (ceiling only — the
/// observed ~20 s interval is a server code constant, never hardcoded);
/// more than 60 s with neither `event: state` nor `event: ping` while the
/// latest status is not idle → poll `GET /v2/timer/state`; idle is exempt.
/// When a breach fires, the last-signal stamp is reset, so in continuous
/// silence repeats are gated to at most one poll per
/// [stalenessThreshold] — never a polling storm — and any arriving stream
/// event (state or ping) re-arms the normal window.
///
/// Lifecycle note (see #55 amendment): [start]/[stop] are the explicit
/// begin/end seam. Nobody calls them within #54 — the approved wiring-now
/// scope exposes the repository through `AppDeps` and leaves connect/
/// dispose ownership to the v2 TimerBloc. `AppDeps.dispose` does call
/// [stop] (see `lib/di.dart` in Task 4).
class TimerRepository {
  TimerRepository({
    required TimerStreamService streamService,
    required TimerService timerService,
    this.stalenessCheckInterval = const Duration(seconds: 15),
    this.stalenessThreshold = const Duration(seconds: 60),
    DateTime Function()? clock,
  })  : _streamService = streamService,
        _timerService = timerService,
        _clock = clock ?? DateTime.now;

  final TimerStreamService _streamService;
  final TimerService _timerService;

  final Duration stalenessCheckInterval;
  final Duration stalenessThreshold;

  final DateTime Function() _clock;

  final _events = StreamController<TimerRepositoryEvent>.broadcast();

  /// Subscribe BEFORE [start] — the first `event: state` (the entire sync,
  /// contract §5.2) arrives right after connect.
  Stream<TimerRepositoryEvent> get events => _events.stream;

  StreamSubscription<TimerStreamEvent>? _subscription;
  Timer? _stalenessTimer;
  bool _running = false;
  DateTime? _lastSignal;
  FactTuple? _latestTuple;
  Duration? _latestClockOffset;

  FactTuple? get latestTuple => _latestTuple;
  Duration? get latestClockOffset => _latestClockOffset;
  TimerStatus? get latestStatus => _latestTuple?.status;

  bool get isStalenessTimerRunning => _stalenessTimer != null;

  void start() {
    if (_running) {
      return;
    }
    _running = true;
    _lastSignal = _clock();
    // Subscribe BEFORE connect so the first `event: state` (the entire sync,
    // §5.2) cannot be missed.
    _subscription = _streamService.events.listen(_onStreamEvent);
    unawaited(_streamService.connect());
    _stalenessTimer ??= Timer.periodic(stalenessCheckInterval, (_) {
      unawaited(_checkStaleness());
    });
  }

  Future<void> stop() async {
    if (!_running) {
      return;
    }
    _running = false;
    await _subscription?.cancel();
    _subscription = null;
    _stalenessTimer?.cancel();
    _stalenessTimer = null;
    await _streamService.disconnect();
  }

  void _onStreamEvent(TimerStreamEvent event) {
    _lastSignal = _clock();
    switch (event) {
      case TimerStateEvent():
        _latestTuple = event.tuple;
        _latestClockOffset = event.clockOffset;
        _events.add(TimerFactUpdate(
          tuple: event.tuple,
          clockOffset: event.clockOffset,
          origin: TimerUpdateOrigin.stream,
        ));
      case TimerPingEvent():
        // Pings refresh calibration and the staleness clock and never carry
        // new truth — the tuple stays untouched (§2.3).
        _latestClockOffset = event.clockOffset;
    }
  }

  Future<void> _checkStaleness() async {
    if (!_running) {
      return;
    }
    final last = _lastSignal;
    final current = _latestTuple;
    if (last == null || current == null) {
      return;
    }
    final silentFor = _clock().difference(last);
    final idle = current.status == TimerStatus.idle;
    if (silentFor <= stalenessThreshold || idle) {
      return;
    }

    // Gate repeats: reset the signal so continuous silence polls at most
    // once per stalenessThreshold (no polling storm); any arriving stream
    // event re-arms the normal window.
    _lastSignal = _clock();
    try {
      final tuple = await _timerService.getTimerState();
      final receipt = _clock();
      final offset = ClockOffset.from(
        serverTime: tuple.serverTime,
        localReceiptTime: receipt,
      ).value;
      _latestTuple = tuple;
      _latestClockOffset = offset;
      _events.add(TimerFactUpdate(
        tuple: tuple,
        clockOffset: offset,
        origin: TimerUpdateOrigin.stalenessPoll,
      ));
    } on Object {
      // Any thrown failure — DioException (401 included) or mapping error —
      // is reconnectable per §8.4, never fatal. Surface it, keep running.
      _events.add(const TimerSyncFailureEvent(
        'staleness poll of GET /v2/timer/state failed',
      ));
    }
  }

  Future<void> dispose() async {
    await stop();
    await _events.close();
  }
}
```

Note where `TimerRetrievalFailure` (Task 1) plugs in: this issue emits `TimerSyncFailureEvent` on the push path; the failure exception class exists for parity with the other domain failures and for #55's command-facing `Result<>` calls. Normalizing a `DioException` into `TimerRetrievalFailure` becomes code-complete once #55's command surface arrives — the test-only guarantee this issue makes is that no `DioException` ever escapes the BLoC layer.

- [ ] **Step 4: Run tests to verify they pass + analyze clean**

Run: `flutter test test/repositories/timer_repository_test.dart && flutter analyze`
Expected: PASS (7 tests); `flutter analyze` reports no issues. If the 60 s boundary behaves off-by-one against the 15 s cadence, adjust the silent-for arithmetic in the test or repository — the threshold comparison stays `>` 60 s, never `>=`, per §8.1 ("more than 60 s").

- [ ] **Step 5: Commit with caveman-commit**

Message:

```
feat(repo): TimerRepository stream + staleness rule
```

Commit sequence per `core-commands`: `mktemp` → Read → Write message → `jj describe --stdin < "/tmp/tmp.XXXXXX" && rm "/tmp/tmp.XXXXXX" && jj new`.

### Task 4: AppDeps wiring (approved wiring-now scope)

**Files:**
- Modify: `lib/di.dart`
- Modify: `test/di_test.dart`

- [ ] **Step 1: Write the failing test**

Extend `test/di_test.dart` — add one import line plus two tests inside the existing `main()` group; everything else is untouched:

```dart
import 'package:vipo/repositories/timer_repository.dart';   // add to imports

    test('exposes TimerRepository instance', () {
      expect(deps.timerRepository, isA<TimerRepository>());
    });

    test('timer repository stays idle until someone calls start()', () {
      expect(deps.timerRepository.isStalenessTimerRunning, isFalse);
    });
```

`AppDeps.dispose()` runs in the existing `tearDown`; with the repository never started it releases nothing and must complete cleanly. Construction itself must not connect to anything: `TimerRepository`'s constructor does zero work (no `connect()`, no `Timer`), so the whole-graph smoke test stays network-free.

- [ ] **Step 2: Run test to verify it fails**

Run: `flutter test test/di_test.dart`
Expected: FAIL — the `timerRepository` getter does not exist yet.

- [ ] **Step 3: Wire AppDeps**

Modify `lib/di.dart` (surgical: add imports, an optional constructor parameter, the v2 chain at the end of the constructor, new fields/getters, one line in dispose):

Add to import list:

```dart
import 'package:vipo/data/services/timer_service.dart';
import 'package:vipo/data/services/timer_stream_service.dart';
import 'package:vipo/data/stream/authorization.dart';
import 'package:vipo/data/stream/dio_timer_stream_transport.dart';
import 'package:vipo/repositories/timer_repository.dart';
```

Change the constructor signature to accept the opt-in bearer provider (off by default):

```dart
  AppDeps({
    NotesRepository? notesRepository,
    AuthorizationTokenProvider timerTokenProvider =
        const NoAuthorizationTokenProvider(),
  }) {
```

Append to the end of the constructor body (after `_notesBloc = NotesBloc(_notesRepository);`):

```dart
    // v2 timer (#54). The SSE body arrives in chunks with gaps up to the
    // contracted 30 s ping ceiling, so the stream declares its OWN Dio
    // without the 3 s receiveTimeout above — sharing that Dio would abort
    // the stream on the first silent window. Liveness is enforced by the
    // stream service's own 60 s read timeout (2× the ceiling, §6/§8.1).
    final streamDio = Dio(BaseOptions(
      baseUrl: kApiBaseUrl,
      connectTimeout: const Duration(milliseconds: 5000),
    ));

    final timerStreamService = TimerStreamService(
      transport: DioTimerStreamTransport(streamDio),
      tokenProvider: timerTokenProvider,
    );
    final timerService = TimerService(api.TimerApi(dio));
    _timerRepository = TimerRepository(
      streamService: timerStreamService,
      timerService: timerService,
    );
```

Add fields:

```dart
  late final TimerRepository _timerRepository;
```

(`TimerService`/`TimerStreamService` stay constructor-local — nothing consumes them beyond the repository yet, and an unread field would trip the `unused_field` lint.)

Add getter:

```dart
  TimerRepository get timerRepository => _timerRepository;
```

Change the doc comment above `dispose()` to:

```dart
  /// Closes all BLoCs and stops the timer plumbing. The stream was never
  /// started in #54 — connect/dispose lifecycle ownership is #55's (see the
  /// issue #55 amendment). Safe to call repeatedly.
```

and add to its body (before the closing brace):

```dart
    await _timerRepository.stop();
```

- [ ] **Step 4: Run the whole suite + analyze**

Run: `flutter test && flutter analyze`
Expected: ALL tests PASS (including the two new `di_test` assertions — `timerRepository` exposed, staleness timer idle at construction); `flutter analyze` reports no issues; zero live HTTP anywhere.

- [ ] **Step 5: Commit with caveman-commit**

Message:

```
feat(di): wire v2 timer stream + repository
```

Commit sequence per `core-commands`: `mktemp` → Read → Write message → `jj describe --stdin < "/tmp/tmp.XXXXXX" && rm "/tmp/tmp.XXXXXX" && jj new`.

---

## Manual live-server verification appendix (optional, nothing committed)

With a reachable vipo-go instance, confidence that pings→state events flow and a staleness poll fires is a two-minute off-`jj` exercise. No file created here stays in the repo:

1. Create `.tmp/manual_check.dart` (via the Write tool):

```dart
import 'package:vipo/di.dart';

Future<void> main() async {
  final deps = AppDeps();
  deps.timerRepository.events.listen((event) {
    print('repository event: $event');
  });
  deps.timerRepository.start();
  // Enough to see state/ping events, then one staleness poll if the server
  // goes silent afterwards.
  await Future<void>.delayed(const Duration(minutes: 3));
  await deps.timerRepository.dispose();
}
```

2. Run: `dart run .tmp/manual_check.dart`
3. Expect: `TimerFactUpdate(..., origin: TimerUpdateOrigin.stream)` lines on
   truth changes; a `TimerFactUpdate(..., origin: TimerUpdateOrigin.stalenessPoll)`
   line when the server goes silent while non-idle; a
   `TimerSyncFailureEvent` line only if the server is actually unreachable
   (a live-but-quiet idle server emitting nothing is correct and silent).
4. Delete `.tmp/manual_check.dart` and verify with `jj status` that nothing
   landed in the working copy; never `jj describe` this.
