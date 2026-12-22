// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'timer_state.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

TimerState _$TimerStateFromJson(Map<String, dynamic> json) => $checkedCreate(
  'TimerState',
  json,
  ($checkedConvert) {
    $checkKeys(
      json,
      requiredKeys: const ['status', 'duration_ms', 'pauses', 'server_time'],
    );
    final val = TimerState(
      status: $checkedConvert(
        'status',
        (v) => $enumDecode(_$TimerStatusEnumMap, v),
      ),
      durationMs: $checkedConvert('duration_ms', (v) => (v as num).toInt()),
      pauses: $checkedConvert(
        'pauses',
        (v) => (v as List<dynamic>)
            .map((e) => TimerPauseInterval.fromJson(e as Map<String, dynamic>))
            .toList(),
      ),
      serverTime: $checkedConvert(
        'server_time',
        (v) => DateTime.parse(v as String),
      ),
      startedAt: $checkedConvert(
        'started_at',
        (v) => v == null ? null : DateTime.parse(v as String),
      ),
      announcedEnd: $checkedConvert(
        'announced_end',
        (v) => v == null ? null : DateTime.parse(v as String),
      ),
      lastChange: $checkedConvert(
        'last_change',
        (v) => v == null ? null : DateTime.parse(v as String),
      ),
    );
    return val;
  },
  fieldKeyMap: const {
    'durationMs': 'duration_ms',
    'serverTime': 'server_time',
    'startedAt': 'started_at',
    'announcedEnd': 'announced_end',
    'lastChange': 'last_change',
  },
);

Map<String, dynamic> _$TimerStateToJson(TimerState instance) =>
    <String, dynamic>{
      'status': _$TimerStatusEnumMap[instance.status]!,
      'duration_ms': instance.durationMs,
      'pauses': instance.pauses.map((e) => e.toJson()).toList(),
      'server_time': instance.serverTime.toIso8601String(),
      'started_at': ?instance.startedAt?.toIso8601String(),
      'announced_end': ?instance.announcedEnd?.toIso8601String(),
      'last_change': ?instance.lastChange?.toIso8601String(),
    };

const _$TimerStatusEnumMap = {
  TimerStatus.idle: 'idle',
  TimerStatus.running: 'running',
  TimerStatus.paused: 'paused',
  TimerStatus.overtime: 'overtime',
  TimerStatus.overtimePaused: 'overtime_paused',
};
