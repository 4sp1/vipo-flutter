import 'package:flutter_test/flutter_test.dart';
import 'package:vipo/domain/models/fact_tuple.dart';
import 'package:vipo/domain/models/timer_status.dart';

void main() {
  test('TimerStatus has exactly the five v2 phases', () {
    expect(TimerStatus.values.length, 5);
    expect(
      TimerStatus.values,
      containsAll([
        TimerStatus.idle,
        TimerStatus.running,
        TimerStatus.paused,
        TimerStatus.overtime,
        TimerStatus.overtimePaused,
      ]),
    );
  });

  test('FactTuple equality is value-based', () {
    final a = FactTuple(
      status: TimerStatus.paused,
      durationMs: 1200000,
      pauses: [TimerPauseInterval(pausedAt: DateTime.parse('2026-12-22T10:00:00Z'))],
      serverTime: DateTime.parse('2026-12-22T10:01:00Z'),
      startedAt: DateTime.parse('2026-12-22T09:40:00Z'),
      announcedEnd: DateTime.parse('2026-12-22T10:00:00Z'),
      lastChange: DateTime.parse('2026-12-22T10:00:00Z'),
    );
    final b = FactTuple(
      status: TimerStatus.paused,
      durationMs: 1200000,
      pauses: [TimerPauseInterval(pausedAt: DateTime.parse('2026-12-22T10:00:00Z'))],
      serverTime: DateTime.parse('2026-12-22T10:01:00Z'),
      startedAt: DateTime.parse('2026-12-22T09:40:00Z'),
      announcedEnd: DateTime.parse('2026-12-22T10:00:00Z'),
      lastChange: DateTime.parse('2026-12-22T10:00:00Z'),
    );
    expect(a, equals(b));

    final minimal = FactTuple(
      status: TimerStatus.paused,
      durationMs: 1200000,
      pauses: const [],
      serverTime: DateTime.parse('2026-12-22T10:01:00Z'),
    );
    expect(minimal.status, TimerStatus.paused);
  });

  test('pause intervals compare on both fields', () {
    final open = TimerPauseInterval(pausedAt: DateTime.parse('2026-12-22T10:00:00Z'));
    final closed = TimerPauseInterval(
      pausedAt: DateTime.parse('2026-12-22T10:00:00Z'),
      resumedAt: DateTime.parse('2026-12-22T10:02:00Z'),
    );
    expect(open, isNot(equals(closed)));
    expect(TimerPauseInterval(pausedAt: open.pausedAt, resumedAt: open.resumedAt), open);
  });
}
