import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:vipo/domain/models/log_action.dart';
import 'package:vipo/domain/models/log_entry.dart';
import 'package:vipo/domain/result.dart';
import 'package:vipo/repositories/logs_repository.dart';
import 'logs_event.dart';
import 'logs_state.dart';

class LogsBloc extends Bloc<LogsEvent, LogsState> {
  LogsBloc(this._logsRepository) : super(LogsInitial()) {
    on<LogsFetchRequested>(_onFetchRequested);
    on<LogCreated>(_onLogCreated);
  }

  final LogsRepository _logsRepository;

  Future<void> _onFetchRequested(
    LogsFetchRequested event,
    Emitter<LogsState> emit,
  ) async {
    emit(LogsLoadInProgress());
    final result = await _logsRepository.getLogs();
    if (result is Success<List<LogEntry>>) {
      final (loadable, excluded) = _partition(result.value);
      emit(LogsLoadSuccess(loadable, excluded: excluded));
    } else if (result is Failure<List<LogEntry>>) {
      emit(LogsLoadFailure(result.exception.toString()));
    }
  }

  Future<void> _onLogCreated(
    LogCreated event,
    Emitter<LogsState> emit,
  ) async {
    final result = await _logsRepository.createLog(event.entry);
    if (result is Success<LogEntry>) {
      final success =
          state is LogsLoadSuccess ? state as LogsLoadSuccess : null;
      emit(LogsLoadSuccess(
        [...success?.entries ?? const <LogEntry>[], result.value],
        excluded: success?.excluded ?? const <LogEntry>[],
      ));
    }
    // On failure: do not emit — state stays unchanged (see plan SN-6).
  }

  /// Contract rule (4sp1/vipo-go @ 019d4321, client-contract.md §3.4):
  /// the 7-15 band (decodes to `LogAction.unknown`) must be excluded from
  /// history. Skipped-with-record, never an exception.
  static (List<LogEntry>, List<LogEntry>) _partition(List<LogEntry> entries) {
    final loadable = <LogEntry>[];
    final excluded = <LogEntry>[];
    for (final e in entries) {
      e.action == LogAction.unknown ? excluded.add(e) : loadable.add(e);
    }
    return (List.unmodifiable(loadable), List.unmodifiable(excluded));
  }
}