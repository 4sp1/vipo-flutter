import 'package:vipo/data/api/src/model/log_entry.dart' as api;
import 'package:vipo/data/api/src/model/log_action.dart' as api;
import 'package:vipo/data/api/src/model/create_log_entry_request.dart' as api;
import 'package:vipo/domain/models/log_action.dart';
import 'package:vipo/domain/models/log_entry.dart';
import 'package:vipo/domain/models/timer_mode.dart';
import 'package:vipo/domain/mappers/pomodoro_state_mapper.dart';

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

LogAction _toDomainLogAction(api.LogAction a) {
  switch (a) {
    case api.LogAction.start:
      return LogAction.start;
    case api.LogAction.pause:
      return LogAction.pause;
    case api.LogAction.resume:
      return LogAction.resume;
    case api.LogAction.reset:
      return LogAction.reset;
    case api.LogAction.expire:
      return LogAction.expire;
    case api.LogAction.select:
      return LogAction.select;
  }
}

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

/// Converts the generated API `LogEntry` into the domain `LogEntry`.
///
/// Field mapping: id (int->String), session -> pomodoroState,
/// action -> action, timestamp -> createdAt. `payload` is dropped.
LogEntry toDomainLogEntry(api.LogEntry apiEntry) {
  return LogEntry(
    id: apiEntry.id.toString(),
    pomodoroState: toTimerMode(apiEntry.session),
    action: _toDomainLogAction(apiEntry.action),
    createdAt: apiEntry.timestamp,
  );
}

/// Converts the domain `LogEntry` into the generated API `LogEntry`.
///
/// `payload` is set to `null` (the API field is optional).
/// Throws `FormatException` if [domainEntry.id] is not a valid integer.
api.LogEntry toApiLogEntry(LogEntry domainEntry) {
  return api.LogEntry(
    id: int.parse(domainEntry.id),
    action: _toApiLogAction(domainEntry.action),
    session: toApiPomodoroState(domainEntry.pomodoroState),
    timestamp: domainEntry.createdAt,
    payload: null,
  );
}

/// Builds the generated `CreateLogEntryRequest` from a domain `LogEntry`.
///
/// Only `action` and `session` are carried over — the server assigns `id`
/// and `timestamp`, and `payload` is intentionally left `null`. Reuses the
/// private `_toApiLogAction` helper defined above.
///
/// Throws [ArgumentError] for v2 session values and `LogAction.unknown` —
/// the server records those itself.
api.CreateLogEntryRequest toCreateLogEntryRequest(LogEntry domainEntry) {
  return api.CreateLogEntryRequest(
    action: _toApiLogAction(domainEntry.action),
    session: toApiPomodoroState(domainEntry.pomodoroState),
  );
}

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