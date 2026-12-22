// ignore_for_file: type=lint
//
// AUTO-GENERATED FILE, DO NOT MODIFY!
//

// ignore_for_file: unused_element
import 'package:copy_with_extension/copy_with_extension.dart';
import 'package:json_annotation/json_annotation.dart';

part 'timer_start_request.g.dart';


@CopyWith()
@JsonSerializable(
  checked: true,
  createToJson: true,
  disallowUnrecognizedKeys: false,
  explicitToJson: true,
)
class TimerStartRequest {
  /// Returns a new [TimerStartRequest] instance.
  TimerStartRequest({

    required  this.durationMs,
  });

          // minimum: 1
  @JsonKey(
    
    name: r'duration_ms',
    required: true,
    includeIfNull: false,
  )


  final int durationMs;





    @override
    bool operator ==(Object other) => identical(this, other) || other is TimerStartRequest &&
      other.durationMs == durationMs;

    @override
    int get hashCode =>
        durationMs.hashCode;

  factory TimerStartRequest.fromJson(Map<String, dynamic> json) => _$TimerStartRequestFromJson(json);

  Map<String, dynamic> toJson() => _$TimerStartRequestToJson(this);

  @override
  String toString() {
    return toJson().toString();
  }

}

