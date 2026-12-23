import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:vipo/data/api/vipo_api.dart' as api;
import 'package:vipo/data/services/logs_service.dart';
import 'package:vipo/domain/models/log_action.dart';
import 'package:vipo/domain/models/log_entry.dart';
import 'package:vipo/domain/models/timer_mode.dart';

class MockLogsApi extends Mock implements api.LogsApi {}

class MockDio extends Mock implements Dio {}

void main() {
  late MockLogsApi mockApi;
  late MockDio mockDio;
  late LogsService service;
  final ts = DateTime.utc(2026, 1, 1, 9, 0, 0);

  setUpAll(() {
    registerFallbackValue(
      api.CreateLogEntryRequest(
        action: api.LogAction.start,
        session: api.PomodoroState.work,
      ),
    );
  });

  setUp(() {
    mockApi = MockLogsApi();
    mockDio = MockDio();
    registerFallbackValue(Options());
    service = LogsService(mockApi, mockDio);
  });

  Response<T> okResponse<T>(T data) => Response<T>(
    requestOptions: RequestOptions(path: '/any'),
    data: data,
    statusCode: 200,
  );

  group('LogsService.createLog', () {
    test(
      'builds request, calls LogsApi.createLogEntry, returns mapped LogEntry',
      () async {
        final apiEntry = api.LogEntry(
          id: 42,
          action: api.LogAction.start,
          session: api.PomodoroState.work,
          timestamp: ts,
        );
        when(
          () => mockApi.createLogEntry(
            createLogEntryRequest: any(named: 'createLogEntryRequest'),
          ),
        ).thenAnswer((_) async => okResponse<api.LogEntry>(apiEntry));

        final input = LogEntry(
          id: '0',
          pomodoroState: TimerMode.work,
          action: LogAction.start,
          createdAt: ts,
        );
        final result = await service.createLog(input);

        expect(result, isA<LogEntry>());
        expect(result.id, '42');
        expect(result.action, LogAction.start);
        expect(result.pomodoroState, TimerMode.work);
        expect(result.createdAt, ts);
        final captured =
            verify(
                  () => mockApi.createLogEntry(
                    createLogEntryRequest: captureAny(
                      named: 'createLogEntryRequest',
                    ),
                  ),
                ).captured.single
                as api.CreateLogEntryRequest;
        expect(captured.action, api.LogAction.start);
        expect(captured.session, api.PomodoroState.work);
        expect(captured.payload, isNull);
      },
    );
  });

  group('LogsService.getLogs (raw tolerant listing)', () {
    test('decodes raw JSON entries, skipping malformed ones', () async {
      when(
        () => mockDio.get<String>(
          '/v1/logs',
          queryParameters: any(named: 'queryParameters'),
          options: any(named: 'options'),
        ),
      ).thenAnswer(
        (_) async => Response<String>(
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
        ),
      );

      final result = await service.getLogs();

      expect(result.length, 2);
      expect(result[0].id, '1');
      expect(result[0].action, LogAction.start);
      expect(result[1].id, '2');
      expect(result[1].action, LogAction.sessionStopped);
      expect(result[1].pomodoroState, TimerMode.shortBreak);
      verify(
        () => mockDio.get<String>(
          '/v1/logs',
          queryParameters: any(named: 'queryParameters'),
          options: any(named: 'options'),
        ),
      ).called(1);
    });

    test(
      'landmine 7 decodes to labeled unknown and is still returned',
      () async {
        when(
          () => mockDio.get<String>(
            '/v1/logs',
            queryParameters: any(named: 'queryParameters'),
            options: any(named: 'options'),
          ),
        ).thenAnswer(
          (_) async => Response<String>(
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
          ),
        );

        final result = await service.getLogs();

        expect(result.single.action, LogAction.unknown);
        expect(result.single.rawAction, '7');
      },
    );

    test('returns empty list on empty/null entries body', () async {
      when(
        () => mockDio.get<String>(
          '/v1/logs',
          queryParameters: any(named: 'queryParameters'),
          options: any(named: 'options'),
        ),
      ).thenAnswer(
        (_) async => Response<String>(
          requestOptions: RequestOptions(path: '/v1/logs'),
          data: jsonEncode({'total': 0}),
        ),
      );

      final result = await service.getLogs();

      expect(result, isEmpty);
    });

    test('getLogs propagates DioException unswallowed', () async {
      when(
        () => mockDio.get<String>(
          '/v1/logs',
          queryParameters: any(named: 'queryParameters'),
          options: any(named: 'options'),
        ),
      ).thenThrow(
        DioException(
          requestOptions: RequestOptions(path: '/v1/logs'),
          type: DioExceptionType.badResponse,
          message: 'boom',
        ),
      );

      expect(() => service.getLogs(), throwsA(isA<DioException>()));
    });
  });

  group(
    'LogsService error propagation (DioException surfaces unswallowed)',
    () {
      DioException dioErr({int? statusCode}) {
        final response = statusCode == null
            ? null
            : Response<void>(
                requestOptions: RequestOptions(path: '/log'),
                statusCode: statusCode,
              );
        return DioException(
          requestOptions: RequestOptions(path: '/log'),
          response: response,
          type: DioExceptionType.badResponse,
          message: 'boom',
        );
      }

      test(
        'createLog propagates DioException from LogsApi.createLogEntry',
        () async {
          when(
            () => mockApi.createLogEntry(
              createLogEntryRequest: any(named: 'createLogEntryRequest'),
            ),
          ).thenThrow(dioErr(statusCode: 500));

          final input = LogEntry(
            id: '0',
            pomodoroState: TimerMode.work,
            action: LogAction.start,
            createdAt: ts,
          );

          await expectLater(
            service.createLog(input),
            throwsA(isA<DioException>()),
          );
          verify(
            () => mockApi.createLogEntry(
              createLogEntryRequest: any(named: 'createLogEntryRequest'),
            ),
          ).called(1);
        },
      );
    },
  );
}
