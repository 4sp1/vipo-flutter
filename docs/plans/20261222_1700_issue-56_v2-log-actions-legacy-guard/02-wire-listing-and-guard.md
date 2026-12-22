# 02 — Raw log listing service + LogsBloc landmine guard

> **For agentic workers:** REQUIRED SUB-SKILL: Use supervised-plan-execution to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Route `GET /v1/logs` history through a raw, tolerant decode path (v2 numeric actions and the 7–15 landmine band can no longer crash generated deserialization), and make `LogsBloc` exclude landmine-band entries from rendered history while recording them in state.

**Architecture:** `LogsService.getLogs` no longer uses the generated `LogsApi.listLogEntries` (its typed decoder throws on any non-string action). It performs the GET itself via a constructor-injected `Dio` in plain-text mode and decodes entries with `logEntryFromRawMap` from sub-plan 01. `createLog` still uses the generated `LogsApi` (legacy-six actions only). `LogsBloc` partitions fetched entries into `entries` (rendered) and `excluded` (recorded). `LogsRepository` is untouched — it still only normalizes `DioException`.

**Tech Stack:** Dart ^3.10.4, dio (already a direct dependency), flutter_test, mocktail, bloc_test.

---

### Task 1: `LogsService` raw listing

**Files:**
- Modify: `lib/data/services/logs_service.dart`
- Modify: `lib/di.dart:39`
- Modify: `test/data/services/logs_service_test.dart`
- Modify: `test/repositories/logs_repository_test.dart`

- [ ] **Step 1: Write the failing tests**

In `test/data/services/logs_service_test.dart`, make exactly these changes:

1. Add imports at the top:

```dart
import 'dart:convert';
import 'package:dio/dio.dart';
```

(import of `DioException`/`Response`/`RequestOptions`/`Options` comes from `package:dio/dio.dart`; keep the existing imports.)

2. Add a Dio mock next to the existing one:

```dart
class MockDio extends Mock implements Dio {}
```

3. In the file's `setUp`, find `late LogsService service;` and add beside it: `late MockDio mockDio;`. Then replace the line `service = LogsService(mockApi);` with:

```dart
    mockDio = MockDio();
    registerFallbackValue<Options>(Options());
    service = LogsService(mockApi, mockDio);
```

4. Replace the group `group('LogsService.getLogs', () { ... })` (lines 73–112 in the current file) with:

```dart
  group('LogsService.getLogs (raw tolerant listing)', () {
    test('decodes raw JSON entries, skipping malformed ones', () async {
      when(() => mockDio.get<String>(
            '/v1/logs',
            queryParameters: any(named: 'queryParameters'),
            options: any(named: 'options'),
          )).thenAnswer((_) async => Response<String>(
            requestOptions: RequestOptions(path: '/v1/logs'),
            data: jsonEncode({
              'entries': [
                {
                  'id': 1,
                  'action': 'start',
                  'session': 'work',
                  'timestamp': '2026-12-22T10:00:00Z',
                },
                {
                  'id': 2,
                  'action': 19,
                  'session': 2,
                  'timestamp': '2026-12-22T10:05:00Z',
                },
                {
                  'id': 'bogus',
                  'action': 'start',
                  'session': 'work',
                  'timestamp': '2026-12-22T10:05:00Z',
                },
              ],
              'total': 3,
            }),
          ));

      final result = await service.getLogs();

      expect(result.length, 2);
      expect(result[0].id, '1');
      expect(result[0].action, LogAction.start);
      expect(result[1].id, '2');
      expect(result[1].action, LogAction.sessionStopped);
      expect(result[1].pomodoroState, TimerMode.shortBreak);
      verify(() => mockDio.get<String>(
            '/v1/logs',
            queryParameters: any(named: 'queryParameters'),
            options: any(named: 'options'),
          )).called(1);
    });

    test('landmine 7 decodes to labeled unknown and is still returned', () async {
      when(() => mockDio.get<String>(
            '/v1/logs',
            queryParameters: any(named: 'queryParameters'),
            options: any(named: 'options'),
          )).thenAnswer((_) async => Response<String>(
            requestOptions: RequestOptions(path: '/v1/logs'),
            data: jsonEncode({
              'entries': [
                {
                  'id': 7,
                  'action': 7,
                  'session': 'work',
                  'timestamp': '2026-12-22T10:00:00Z',
                },
              ],
            }),
          ));

      final result = await service.getLogs();

      expect(result.single.action, LogAction.unknown);
      expect(result.single.rawAction, '7');
    });

    test('returns empty list on empty/null entries body', () async {
      when(() => mockDio.get<String>(
            '/v1/logs',
            queryParameters: any(named: 'queryParameters'),
            options: any(named: 'options'),
          )).thenAnswer((_) async => Response<String>(
            requestOptions: RequestOptions(path: '/v1/logs'),
            data: jsonEncode({'total': 0}),
          ));

      final result = await service.getLogs();

      expect(result, isEmpty);
    });

    test('getLogs propagates DioException unswallowed', () async {
      when(() => mockDio.get<String>(
            '/v1/logs',
            queryParameters: any(named: 'queryParameters'),
            options: any(named: 'options'),
          )).thenThrow(DioException(
        requestOptions: RequestOptions(path: '/v1/logs'),
        type: DioExceptionType.badResponse,
        message: 'boom',
      ));

      expect(
        () => service.getLogs(),
        throwsA(isA<DioException>()),
      );
    });
  });
```

5. In the error-propagation group (`group('LogsService error propagation (DioException surfaces unswallowed)', ...)`, line 113 onward), **delete the test named `'getLogs propagates DioException from LogsApi.listLogEntries'`** — the new `getLogs` group already ships a replacement (`propagates DioException unswallowed`) stubbing `mockDio.get<String>` instead of `mockApi.listLogEntries()`, and the old test would fail because `getLogs` no longer calls `listLogEntries`.

6. The `createLog` groups and the `createLog` propagation test stay untouched — they keep using `mockApi` through the same constructor slot.

7. In `test/repositories/logs_repository_test.dart`, append inside `main()` (a new group after the existing `getLogs` group):

```dart
  group('LogsRepository.getLogs carries v2/landmine labels through', () {
    test('unknown-labeled landmine entry arrives as Result.success unfiltered',
        () async {
      final landmine = LogEntry(
        id: '7',
        pomodoroState: TimerMode.work,
        action: LogAction.unknown,
        createdAt: ts,
        rawAction: '7',
      );
      when(() => mockService.getLogs())
          .thenAnswer((_) async => [landmine]);

      final result = await repo.getLogs();

      expect(result, isA<Success<List<LogEntry>>>());
      expect((result as Success<List<LogEntry>>).value, [landmine]);
    });

    test('v2 session entry arrives as Result.success', () async {
      final v2Entry = LogEntry(
        id: '21',
        pomodoroState: TimerMode.work,
        action: LogAction.sessionAnnounced,
        createdAt: ts,
        rawAction: '21',
      );
      when(() => mockService.getLogs())
          .thenAnswer((_) async => [v2Entry]);

      final result = await repo.getLogs();

      expect((result as Success<List<LogEntry>>).value, [v2Entry]);
    });
  });
```

The repository stays delegation-only by design: it must carry labeled entries through `Result.success` untouched; the band exclusion is the BLoC's job (Task 2).

- [ ] **Step 2: Run test to verify it fails**

Run: `flutter test test/data/services/logs_service_test.dart`
Expected: FAIL — constructor has no `dio` parameter; `mockDio` undeclared.

- [ ] **Step 3: Implement the raw listing**

Replace the entire content of `lib/data/services/logs_service.dart` with:

```dart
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
```

Then in `lib/di.dart`, change line 39 from `_logsService = LogsService(logsApi);` to:

```dart
    _logsService = LogsService(logsApi, dio);
```

- [ ] **Step 4: Run tests to verify they pass**

Run: `flutter test test/data/services/logs_service_test.dart test/repositories/logs_repository_test.dart test/di_test.dart`
Expected: PASS (service and repository tests green; `di_test.dart` still asserts the full graph — it should compile and hold its getters).

- [ ] **Step 5: Run the full suite — do not commit until green**

Run: `flutter analyze && flutter test`
Expected: analyze clean; full suite green. `test/screens/` and `bloc_test` suites use mocked `LogsService` objects (their `getLogs` stubs are `when(() => mockService.getLogs()).thenAnswer(...)` with plain lists — unaffected by the constructor change because mocks stand in for the whole class).

- [ ] **Step 6: Commit with caveman-commit**

Message:

```
feat(services): raw tolerant GET /v1/logs listing

Generated typed decode throws on numeric v2/landmine actions;
plain-text decode labels 7-15 and skips unusable entries instead.
```

Commit sequence as in sub-plan 01 Task 1 Step 8.

### Task 2: LogsBloc landmine band guard

**Files:**
- Modify: `lib/blocs/logs/logs_state.dart`
- Modify: `lib/blocs/logs/logs_bloc.dart`
- Modify: `test/blocs/logs/logs_bloc_test.dart`

- [ ] **Step 1: Write the failing test**

In `test/blocs/logs/logs_bloc_test.dart`, add inside `main()` after the existing `testLogEntry` definition:

```dart
  final landmineEntry = LogEntry(
    id: '7',
    pomodoroState: TimerMode.work,
    action: LogAction.unknown,
    createdAt: DateTime(2025, 1, 1),
    rawAction: '7',
  );

  final sessionEntry = LogEntry(
    id: '8',
    pomodoroState: TimerMode.work,
    action: LogAction.sessionStopped,
    createdAt: DateTime(2025, 1, 1),
  );
```

(The file already imports `LogAction`, `LogEntry`, `TimerMode`.)

Add this bloc test inside the `group('LogsBloc', ...)`:

```dart
    blocTest<LogsBloc, LogsState>(
      'excludes the landmine/unknown band from entries but records it',
      build: () {
        when(() => mockLogsRepository.getLogs()).thenAnswer(
          (_) async => Result.success([testLogEntry, landmineEntry,
              sessionEntry]),
        );
        return LogsBloc(mockLogsRepository);
      },
      act: (bloc) => bloc.add(LogsFetchRequested()),
      expect: () => [
        LogsLoadInProgress(),
        LogsLoadSuccess(
          [testLogEntry, sessionEntry],
          excluded: [landmineEntry],
        ),
      ],
    );

    blocTest<LogsBloc, LogsState>(
      'LogCreated keeps previously excluded entries recorded',
      build: () {
        when(() => mockLogsRepository.getLogs()).thenAnswer(
          (_) async => Result.success([testLogEntry, landmineEntry]),
        );
        when(() => mockLogsRepository.createLog(any()))
            .thenAnswer((_) async => Result.success(sessionEntry));
        return LogsBloc(mockLogsRepository);
      },
      act: (bloc) {
        bloc.add(LogsFetchRequested());
        bloc.add(LogCreated(sessionEntry));
      },
      expect: () => [
        LogsLoadInProgress(),
        LogsLoadSuccess([testLogEntry],
            excluded: [landmineEntry]),
        LogsLoadSuccess([testLogEntry, sessionEntry],
            excluded: [landmineEntry]),
      ],
    );
```

- [ ] **Step 2: Run test to verify it fails**

Run: `flutter test test/blocs/logs/logs_bloc_test.dart`
Expected: FAIL — no `excluded:` named parameter, and the first test's expectation of partition differs from current state passing everything through.

- [ ] **Step 3: Implement the state and the guard**

In `lib/blocs/logs/logs_state.dart`, change `LogsLoadSuccess` to:

```dart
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
```

In `lib/blocs/logs/logs_bloc.dart`, add the import for the action enum (`import 'package:vipo/domain/models/log_action.dart';`) and change `_onFetchRequested` / `_onLogCreated` to:

```dart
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
```

(Records destructuring and tuple returns are stable Dart 3 syntax.)

- [ ] **Step 4: Run tests to verify they pass**

Run: `flutter test test/blocs/logs/logs_bloc_test.dart`
Expected: PASS — the two new tests plus all existing ones (older expectations use the two-positional-arg constructor which defaults `excluded` to `const []`, so they compare equal).

- [ ] **Step 5: Run the full suite — do not commit until green**

Run: `flutter analyze && flutter test`
Expected: analyze clean, full suite green. `notes_screen_test.dart` and `timer_screen_test.dart` do not construct `LogsLoadSuccess`, so nothing outside this block changes.

- [ ] **Step 6: Commit with caveman-commit**

Message:

```
feat(blocs): exclude landmine band from rendered history

7-15 isn't pomodoro history per upstream contract; entries labeled
unknown are recorded in LogsLoadSuccess.excluded instead of thrown.
```

Commit sequence as in sub-plan 01 Task 1 Step 8.

### Task 3: Whole-suite verification (no commit)

**Files:** none (verification only).

- [ ] **Step 1: Run the entire suite exactly once more from clean**

Run: `flutter analyze && flutter test`
Expected: `No issues found!` and every test passing.

- [ ] **Step 2: Verify no live HTTP can happen**

Run: `grep -rn "listLogEntries" lib/ test/`
Expected: only inside `lib/data/api/` (generated, unused by `LogsService.getLogs` now) and no entry under `lib/data/services/` — the listing no longer relies on the generated route.

- [ ] **Step 3: Verify acceptance criteria against the issue**

Re-read `docs/issues/56.md` acceptance criteria and check each against the implemented tests:
- round-trip for every v2 `LogAction` case → `test/domain/log_action_wire_test.dart` (`wireCodeOf` round-trips) and `test/domain/log_entry_wire_test.dart`
- legacy 7 does not crash and is labeled → `test/domain/log_entry_wire_test.dart`, `test/data/services/logs_service_test.dart`, `test/blocs/logs/logs_bloc_test.dart`
- repository/service parsing coverage on `GET /v1/logs` → the service tests in Task 1 (repository is delegation-only, unchanged)

Do not tick the issue file's checkboxes — issue state is user-controlled.
