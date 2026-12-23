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
