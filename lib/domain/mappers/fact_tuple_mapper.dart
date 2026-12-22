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
    pausedAt: apiInterval.pausedAt,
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
///
/// The generated required fields (`status`, `durationMs`, `pauses`,
/// `serverTime`, `pausedAt`) are non-nullable, so mapping is direct.
FactTuple toFactTuple(api.TimerState state) {
  return FactTuple(
    status: toTimerStatus(state.status),
    durationMs: state.durationMs,
    pauses: state.pauses.map(_toDomainPauseInterval).toList(),
    serverTime: state.serverTime,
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
