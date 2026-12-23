import 'package:equatable/equatable.dart';
import 'package:vipo/domain/models/log_entry.dart';

abstract class LogsState extends Equatable {
  const LogsState();
}

class LogsInitial extends LogsState {
  const LogsInitial();

  @override
  List<Object?> get props => [];
}

class LogsLoadInProgress extends LogsState {
  const LogsLoadInProgress();

  @override
  List<Object?> get props => [];
}

class LogsLoadSuccess extends LogsState {
  const LogsLoadSuccess(this.entries, {this.excluded = const []});
  final List<LogEntry> entries;

  /// Fetched entries deliberately not rendered: the 7-15 legacy landmine
  /// band (decodes to `LogAction.unknown`) and, in the future, anything
  /// else the listing path may filter. Recorded, not dropped silently.
  final List<LogEntry> excluded;

  @override
  List<Object?> get props => [entries, excluded];
}

class LogsLoadFailure extends LogsState {
  const LogsLoadFailure(this.message);
  final String message;

  @override
  List<Object?> get props => [message];
}