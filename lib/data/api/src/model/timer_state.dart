// ignore_for_file: type=lint
//
// AUTO-GENERATED FILE, DO NOT MODIFY!
//

// ignore_for_file: unused_element
import 'package:vipo/data/api/src/model/timer_pause_interval.dart';
import 'package:vipo/data/api/src/model/timer_status.dart';
import 'package:copy_with_extension/copy_with_extension.dart';
import 'package:json_annotation/json_annotation.dart';

part 'timer_state.g.dart';


@CopyWith()
@JsonSerializable(
  checked: true,
  createToJson: true,
  disallowUnrecognizedKeys: false,
  explicitToJson: true,
)
class TimerState {
  /// Returns a new [TimerState] instance.
  TimerState({

    required  this.status,

    required  this.durationMs,

    required  this.pauses,

    required  this.serverTime,

     this.startedAt,

     this.announcedEnd,

     this.lastChange,
  });

  @JsonKey(
    
    name: r'status',
    required: true,
    includeIfNull: false,
  )


  final TimerStatus status;



  @JsonKey(
    
    name: r'duration_ms',
    required: true,
    includeIfNull: false,
  )


  final int durationMs;



  @JsonKey(
    
    name: r'pauses',
    required: true,
    includeIfNull: false,
  )


  final List<TimerPauseInterval> pauses;



  @JsonKey(
    
    name: r'server_time',
    required: true,
    includeIfNull: false,
  )


  final DateTime serverTime;



  @JsonKey(
    
    name: r'started_at',
    required: false,
    includeIfNull: false,
  )


  final DateTime? startedAt;



  @JsonKey(
    
    name: r'announced_end',
    required: false,
    includeIfNull: false,
  )


  final DateTime? announcedEnd;



  @JsonKey(
    
    name: r'last_change',
    required: false,
    includeIfNull: false,
  )


  final DateTime? lastChange;





    @override
    bool operator ==(Object other) => identical(this, other) || other is TimerState &&
      other.status == status &&
      other.durationMs == durationMs &&
      other.pauses == pauses &&
      other.serverTime == serverTime &&
      other.startedAt == startedAt &&
      other.announcedEnd == announcedEnd &&
      other.lastChange == lastChange;

    @override
    int get hashCode =>
        status.hashCode +
        durationMs.hashCode +
        pauses.hashCode +
        serverTime.hashCode +
        (startedAt == null ? 0 : startedAt.hashCode) +
        (announcedEnd == null ? 0 : announcedEnd.hashCode) +
        (lastChange == null ? 0 : lastChange.hashCode);

  factory TimerState.fromJson(Map<String, dynamic> json) => _$TimerStateFromJson(json);

  Map<String, dynamic> toJson() => _$TimerStateToJson(this);

  @override
  String toString() {
    return toJson().toString();
  }

}

