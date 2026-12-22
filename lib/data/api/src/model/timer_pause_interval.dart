// ignore_for_file: type=lint
//
// AUTO-GENERATED FILE, DO NOT MODIFY!
//

// ignore_for_file: unused_element
import 'package:copy_with_extension/copy_with_extension.dart';
import 'package:json_annotation/json_annotation.dart';

part 'timer_pause_interval.g.dart';


@CopyWith()
@JsonSerializable(
  checked: true,
  createToJson: true,
  disallowUnrecognizedKeys: false,
  explicitToJson: true,
)
class TimerPauseInterval {
  /// Returns a new [TimerPauseInterval] instance.
  TimerPauseInterval({

    required  this.pausedAt,

     this.resumedAt,
  });

  @JsonKey(
    
    name: r'paused_at',
    required: true,
    includeIfNull: false,
  )


  final DateTime pausedAt;



  @JsonKey(
    
    name: r'resumed_at',
    required: false,
    includeIfNull: false,
  )


  final DateTime? resumedAt;





    @override
    bool operator ==(Object other) => identical(this, other) || other is TimerPauseInterval &&
      other.pausedAt == pausedAt &&
      other.resumedAt == resumedAt;

    @override
    int get hashCode =>
        pausedAt.hashCode +
        (resumedAt == null ? 0 : resumedAt.hashCode);

  factory TimerPauseInterval.fromJson(Map<String, dynamic> json) => _$TimerPauseIntervalFromJson(json);

  Map<String, dynamic> toJson() => _$TimerPauseIntervalToJson(this);

  @override
  String toString() {
    return toJson().toString();
  }

}

