import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:vipo/data/api/vipo_api.dart' as api;
import 'package:vipo/domain/mappers/log_entry_mapper.dart';
import 'package:vipo/domain/models/log_entry.dart';

/// Thin wrapper around the generated [api.LogsApi] and a raw `Dio` listing.
///
/// `createLog` delegates to the generated API (`POST /v1/logs` — legacy six
/// actions only; v2 session actions are recorded by the server itself, so a
/// v2 action can never arrive from `TimerBloc` create paths without an
/// ArgumentError, which is intended).
///
/// `getLogs` bypasses the generated typed decoder on purpose: the upstream
/// contract (4sp1/vipo-go @ 019d4321, client-contract.md §3.4) has `/v1/logs`
/// emitting raw numeric action codes — legacy 1-6, the 7-15 landmine band
/// (excluded downstream by `LogsBloc`, labeled `LogAction.unknown`), and v2
/// 16-21. Typed JSON decoding of those values would throw inside dio, so the
/// fetch runs in plain-text mode and decodes via `logEntryFromRawMap`.
/// `DioException` propagates untouched — error normalization is the
/// repository's responsibility.
class LogsService {
  const LogsService(this._logsApi, this._dio);

  final api.LogsApi _logsApi;
  final Dio _dio;

  /// Creates a log entry on the server and returns the persisted domain copy.
  ///
  /// `entry.id` and `entry.createdAt` are ignored — the server assigns them.
  /// Throws [ArgumentError] when `entry.action` is a v2 session value or
  /// `LogAction.unknown`.
  Future<LogEntry> createLog(LogEntry entry) async {
    final request = toCreateLogEntryRequest(entry);
    final response =
        await _logsApi.createLogEntry(createLogEntryRequest: request);
    return toDomainLogEntry(response.data!);
  }

  /// Lists log entries raw and tolerantly, preserving the generated
  /// defaults (`limit = 50`, `offset = 0`). Malformed entries (bad
  /// `id`/`session`/`timestamp`) are skipped; landmine-band actions are
  /// labeled and returned (the BLoC records them).
  Future<List<LogEntry>> getLogs() async {
    final response = await _dio.get<String>(
      '/v1/logs',
      queryParameters: const {'limit': 50, 'offset': 0},
      options: Options(responseType: ResponseType.plain),
    );
    final data = response.data == null || response.data!.isEmpty
        ? <String, dynamic>{}
        : jsonDecode(response.data!) as Map<String, dynamic>;
    final rawEntries = data['entries'] as List?;
    if (rawEntries == null) {
      return const [];
    }
    final parsed = <LogEntry>[];
    for (final raw in rawEntries) {
      if (raw is! Map<String, dynamic>) {
        continue;
      }
      try {
        parsed.add(logEntryFromRawMap(raw));
      } on FormatException {
        continue;
      }
    }
    return List.unmodifiable(parsed);
  }
}
