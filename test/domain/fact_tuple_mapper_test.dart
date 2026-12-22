import 'package:flutter_test/flutter_test.dart';
import 'package:vipo/data/api/src/model/timer_pause_interval.dart' as api;
import 'package:vipo/data/api/src/model/timer_state.dart' as api;
import 'package:vipo/data/api/src/model/timer_status.dart' as api;
import 'package:vipo/domain/mappers/fact_tuple_mapper.dart';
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
    // generated TimerState compares `pauses` by identity, so judge the
    // round-trip via the wire form instead.
    expect(toApiTimerState(toFactTuple(idleState)).toJson(), idleState.toJson());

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
    expect(
        toApiTimerState(toFactTuple(runningState)).toJson(),
        runningState.toJson());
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
    expect(toApiTimerState(domain).toJson(), state.toJson());
  });
}
