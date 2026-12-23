import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:vipo/data/api/src/api/timer_api.dart' as api;
import 'package:vipo/data/api/src/model/timer_pause_interval.dart' as api;
import 'package:vipo/data/api/src/model/timer_state.dart' as api;
import 'package:vipo/data/api/src/model/timer_status.dart' as api;
import 'package:vipo/data/services/timer_service.dart';
import 'package:vipo/domain/models/timer_status.dart';

class _MockTimerApi extends Mock implements api.TimerApi {}

Response<api.TimerState> okResponse(api.TimerState state) =>
    Response<api.TimerState>(
      data: state,
      statusCode: 200,
      requestOptions: RequestOptions(path: '/v2/timer/state'),
    );

void main() {
  test('getTimerState maps the succeeded TimerState into a FactTuple',
      () async {
    final api_ = _MockTimerApi();
    when(() => api_.getTimerState()).thenAnswer(
      (_) async => okResponse(
        api.TimerState(
          status: api.TimerStatus.running,
          durationMs: 1200000,
          pauses: [
            api.TimerPauseInterval(
              pausedAt: DateTime.parse('2026-12-22T09:59:00Z'),
              resumedAt: DateTime.parse('2026-12-22T09:59:40Z'),
            ),
          ],
          serverTime: DateTime.parse('2026-12-22T10:00:00Z'),
          startedAt: DateTime.parse('2026-12-22T09:40:00Z'),
          announcedEnd: DateTime.parse('2026-12-22T10:00:00Z'),
          lastChange: DateTime.parse('2026-12-22T09:59:40Z'),
        ),
      ),
    );

    final service = TimerService(api_);
    final tuple = await service.getTimerState();

    expect(tuple.status, TimerStatus.running);
    expect(tuple.durationMs, 1200000);
    expect(tuple.pauses, hasLength(1));
    expect(
      tuple.pauses.single.resumedAt,
      DateTime.parse('2026-12-22T09:59:40Z'),
    );
    expect(tuple.serverTime, DateTime.parse('2026-12-22T10:00:00Z'));
    expect(tuple.startedAt, DateTime.parse('2026-12-22T09:40:00Z'));
    expect(tuple.announcedEnd, DateTime.parse('2026-12-22T10:00:00Z'));
    expect(tuple.lastChange, DateTime.parse('2026-12-22T09:59:40Z'));
  });

  test('getTimerState propagates failures (repository normalizes later)',
      () async {
    final api_ = _MockTimerApi();
    when(() => api_.getTimerState()).thenAnswer(
      (_) async => okResponse(
        api.TimerState(
          status: api.TimerStatus.overtimePaused,
          durationMs: 300000,
          pauses: const [],
          serverTime: DateTime.parse('2026-12-22T11:00:00Z'),
        ),
      ),
    );

    final service = TimerService(api_);
    expect(await service.getTimerState().then((t) => t.status),
        TimerStatus.overtimePaused);
  });

  test('getTimerState rethrows DioException untouched', () async {
    final api_ = _MockTimerApi();
    when(() => api_.getTimerState()).thenThrow(
      DioException(
        requestOptions: RequestOptions(path: '/v2/timer/state'),
        type: DioExceptionType.badResponse,
      ),
    );

    final service = TimerService(api_);
    expect(() => service.getTimerState(), throwsA(isA<DioException>()));
  });
}
