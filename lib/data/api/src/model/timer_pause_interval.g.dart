// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'timer_pause_interval.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

TimerPauseInterval _$TimerPauseIntervalFromJson(Map<String, dynamic> json) =>
    $checkedCreate(
      'TimerPauseInterval',
      json,
      ($checkedConvert) {
        $checkKeys(json, requiredKeys: const ['paused_at']);
        final val = TimerPauseInterval(
          pausedAt: $checkedConvert(
            'paused_at',
            (v) => DateTime.parse(v as String),
          ),
          resumedAt: $checkedConvert(
            'resumed_at',
            (v) => v == null ? null : DateTime.parse(v as String),
          ),
        );
        return val;
      },
      fieldKeyMap: const {'pausedAt': 'paused_at', 'resumedAt': 'resumed_at'},
    );

Map<String, dynamic> _$TimerPauseIntervalToJson(TimerPauseInterval instance) =>
    <String, dynamic>{
      'paused_at': instance.pausedAt.toIso8601String(),
      'resumed_at': ?instance.resumedAt?.toIso8601String(),
    };
