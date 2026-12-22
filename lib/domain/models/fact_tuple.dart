import 'package:flutter/foundation.dart' show listEquals;

import 'timer_status.dart';

/// One open-closed pause interval inside a phase.
class TimerPauseInterval {
  const TimerPauseInterval({
    required this.pausedAt,
    this.resumedAt,
  });

  final DateTime pausedAt;
  final DateTime? resumedAt;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is TimerPauseInterval &&
          other.pausedAt == pausedAt &&
          other.resumedAt == resumedAt;

  @override
  int get hashCode => Object.hash(pausedAt, resumedAt);
}

/// Server-owned truth for the v2 timer, one per stream event / snapshot.
///
/// Mirrors the generated `TimerState`: only `duration_ms` + `pauses` are
/// guaranteed present, everything timey is RFC3339 UTC whole seconds.
class FactTuple {
  const FactTuple({
    required this.status,
    required this.durationMs,
    required this.pauses,
    required this.serverTime,
    this.startedAt,
    this.announcedEnd,
    this.lastChange,
  });

  final TimerStatus status;
  final int durationMs;
  final DateTime? startedAt;
  final DateTime? announcedEnd;
  final List<TimerPauseInterval> pauses;
  final DateTime? lastChange;
  final DateTime serverTime;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is FactTuple &&
          other.status == status &&
          other.durationMs == durationMs &&
          other.startedAt == startedAt &&
          other.announcedEnd == announcedEnd &&
          listEquals(other.pauses, pauses) &&
          other.lastChange == lastChange &&
          other.serverTime == serverTime;

  @override
  int get hashCode => Object.hash(status, durationMs, startedAt, announcedEnd,
      Object.hashAll(pauses), lastChange, serverTime);
}
