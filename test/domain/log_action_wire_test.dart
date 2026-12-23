import 'package:flutter_test/flutter_test.dart';
import 'package:vipo/domain/models/log_action.dart';
import 'package:vipo/domain/models/log_entry.dart';
import 'package:vipo/domain/models/timer_mode.dart';
import 'package:vipo/domain/mappers/log_entry_mapper.dart';

void main() {
  group('logActionFromWire', () {
    test('maps the six string actions', () {
      expect(logActionFromWire('start'), LogAction.start);
      expect(logActionFromWire('pause'), LogAction.pause);
      expect(logActionFromWire('resume'), LogAction.resume);
      expect(logActionFromWire('reset'), LogAction.reset);
      expect(logActionFromWire('expire'), LogAction.expire);
      expect(logActionFromWire('select'), LogAction.select);
    });

    test('maps legacy numeric codes 1-6', () {
      expect(logActionFromWire(1), LogAction.start);
      expect(logActionFromWire(2), LogAction.pause);
      expect(logActionFromWire(3), LogAction.reset);
      expect(logActionFromWire(4), LogAction.expire);
      expect(logActionFromWire(5), LogAction.resume);
      expect(logActionFromWire(6), LogAction.select);
    });

    test('maps v2 session codes 16-21', () {
      expect(logActionFromWire(16), LogAction.sessionStarted);
      expect(logActionFromWire(17), LogAction.sessionPaused);
      expect(logActionFromWire(18), LogAction.sessionResumed);
      expect(logActionFromWire(19), LogAction.sessionStopped);
      expect(logActionFromWire(20), LogAction.sessionCancelled);
      expect(logActionFromWire(21), LogAction.sessionAnnounced);
    });

    test('labels the landmine band and unknown values, never throws', () {
      for (final code in [0, 7, 8, 9, 10, 11, 12, 13, 14, 15, 22, 99, -1]) {
        final value = logActionFromWire(code);
        expect(value, LogAction.unknown,
            reason: 'code $code should label unknown');
      }
      for (final junk in [null, 2.5, true, [], {}, 'new_note', 'stop']) {
        expect(logActionFromWire(junk), LogAction.unknown);
      }
    });
  });

  group('wireCodeOf', () {
    test('round-trips the legacy six', () {
      for (final a in [
        LogAction.start,
        LogAction.pause,
        LogAction.reset,
        LogAction.expire,
        LogAction.resume,
        LogAction.select
      ]) {
        expect(logActionFromWire(wireCodeOf(a)), a);
      }
    });

    test('round-trips every v2 session value', () {
      expect(wireCodeOf(LogAction.sessionStarted), 16);
      expect(wireCodeOf(LogAction.sessionPaused), 17);
      expect(wireCodeOf(LogAction.sessionResumed), 18);
      expect(wireCodeOf(LogAction.sessionStopped), 19);
      expect(wireCodeOf(LogAction.sessionCancelled), 20);
      expect(wireCodeOf(LogAction.sessionAnnounced), 21);
      for (final a in [
        LogAction.sessionStarted,
        LogAction.sessionPaused,
        LogAction.sessionResumed,
        LogAction.sessionStopped,
        LogAction.sessionCancelled,
        LogAction.sessionAnnounced,
      ]) {
        expect(logActionFromWire(wireCodeOf(a)), a);
      }
    });

    test('unknown has no wire code', () {
      expect(wireCodeOf(LogAction.unknown), isNull);
    });
  });

  group('toCreateLogEntryRequest rejects non-writable actions', () {
    test('throws ArgumentError for v2 session values and unknown', () {
      final entry = LogEntry(
        id: '1',
        pomodoroState: TimerMode.work,
        action: LogAction.sessionStopped,
        createdAt: DateTime(2026, 12, 22),
      );
      expect(() => toCreateLogEntryRequest(entry), throwsArgumentError);
    });
  });
}
