import 'log_action.dart';
import 'timer_mode.dart';

/// Domain representation of a pomodoro log entry.
///
/// Field mapping vs the generated `lib/data/api/.../log_entry.dart`:
///   id            (String)   <-  id          (int)
///   pomodoroState (TimerMode) <-  session     (PomodoroState)
///   action        (LogAction) <-  action      (LogAction)
///   createdAt     (DateTime) <-  timestamp   (DateTime)
///   rawAction     (String?)   <-  (raw wire action text when non-typed)
///   _             <-           payload      (Object?)  // dropped
class LogEntry {
  const LogEntry({
    required this.id,
    required this.pomodoroState,
    required this.action,
    required this.createdAt,
    this.rawAction,
  });

  final String id;
  final TimerMode pomodoroState;
  final LogAction action;
  final DateTime createdAt;

  /// Literal wire text of [action] when it came from a non-generated
  /// decode path, e.g. `'7'` for a landmine-band entry labeled
  /// `LogAction.unknown`. `null` for ordinary entries.
  final String? rawAction;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is LogEntry &&
          other.id == id &&
          other.pomodoroState == pomodoroState &&
          other.action == action &&
          other.createdAt == createdAt &&
          other.rawAction == rawAction;

  @override
  int get hashCode =>
      Object.hash(id, pomodoroState, action, createdAt, rawAction);

  @override
  String toString() =>
      'LogEntry(id: $id, pomodoroState: $pomodoroState, action: $action, '
      'createdAt: $createdAt, rawAction: $rawAction)';
}