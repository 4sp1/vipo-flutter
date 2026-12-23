import 'package:flutter_test/flutter_test.dart';
import 'package:vipo/domain/models/log_action.dart';
import 'package:vipo/domain/models/timer_mode.dart';
import 'package:vipo/domain/mappers/log_entry_mapper.dart';

void main() {
  group('logEntryFromRawMap', () {
    test('decodes a string-legacy action entry', () {
      final entry = logEntryFromRawMap({
        'id': 12,
        'action': 'start',
        'session': 'work',
        'timestamp': '2026-12-22T10:00:00Z',
      });
      expect(entry.id, '12');
      expect(entry.action, LogAction.start);
      expect(entry.pomodoroState, TimerMode.work);
      expect(entry.createdAt, DateTime.parse('2026-12-22T10:00:00Z'));
      expect(entry.rawAction, isNull);
    });

    test('round-trips every v2 session action from numeric wire form', () {
      final codes = [
        16, 17, 18, 19, 20, 21,
      ];
      final expected = [
        LogAction.sessionStarted,
        LogAction.sessionPaused,
        LogAction.sessionResumed,
        LogAction.sessionStopped,
        LogAction.sessionCancelled,
        LogAction.sessionAnnounced,
      ];
      for (var i = 0; i < codes.length; i++) {
        final entry = logEntryFromRawMap({
          'id': i,
          'action': codes[i],
          'session': 'short_break',
          'timestamp': '2026-12-22T10:00:0${i}Z',
        });
        expect(entry.action, expected[i], reason: 'code ${codes[i]}');
        expect(entry.rawAction, '${codes[i]}');
        expect(entry.pomodoroState, TimerMode.shortBreak);
      }
    });

    test('the landmine 7 is labeled, not thrown', () {
      final entry = logEntryFromRawMap({
        'id': 7,
        'action': 7,
        'session': 'work',
        'timestamp': '2026-12-22T10:00:00Z',
      });
      expect(entry.action, LogAction.unknown);
      expect(entry.rawAction, '7');
      expect(entry.createdAt, DateTime.parse('2026-12-22T10:00:00Z'));
    });

    test('numeric session codes 1-3 map like the API enum', () {
      expect(
          logEntryFromRawMap({
            'id': 1, 'action': 16, 'session': 1,
            'timestamp': '2026-12-22T10:00:00Z',
          }).pomodoroState,
          TimerMode.work);
      expect(
          logEntryFromRawMap({
            'id': 1, 'action': 16, 'session': 2,
            'timestamp': '2026-12-22T10:00:00Z',
          }).pomodoroState,
          TimerMode.shortBreak);
      expect(
          logEntryFromRawMap({
            'id': 1, 'action': 16, 'session': 3,
            'timestamp': '2026-12-22T10:00:00Z',
          }).pomodoroState,
          TimerMode.longBreak);
    });

    test('throws FormatException only for unusable id/session/timestamp', () {
      expect(() => logEntryFromRawMap({
            'id': 'bogus', 'action': 'start', 'session': 'work',
            'timestamp': '2026-12-22T10:00:00Z',
          }), throwsFormatException);
      expect(() => logEntryFromRawMap({
            'id': 1, 'action': 'start', 'session': 'not_a_session',
            'timestamp': '2026-12-22T10:00:00Z',
          }), throwsFormatException);
      expect(() => logEntryFromRawMap({
            'id': 1, 'action': 'start', 'session': 'work',
            'timestamp': 'not-a-date',
          }), throwsFormatException);
    });
  });
}
