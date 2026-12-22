// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'timer_start_request.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

TimerStartRequest _$TimerStartRequestFromJson(Map<String, dynamic> json) =>
    $checkedCreate('TimerStartRequest', json, ($checkedConvert) {
      $checkKeys(json, requiredKeys: const ['duration_ms']);
      final val = TimerStartRequest(
        durationMs: $checkedConvert('duration_ms', (v) => (v as num).toInt()),
      );
      return val;
    }, fieldKeyMap: const {'durationMs': 'duration_ms'});

Map<String, dynamic> _$TimerStartRequestToJson(TimerStartRequest instance) =>
    <String, dynamic>{'duration_ms': instance.durationMs};
