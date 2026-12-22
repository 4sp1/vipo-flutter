// ignore_for_file: type=lint
//
// AUTO-GENERATED FILE, DO NOT MODIFY!
//

// ignore_for_file: unused_element
import 'package:json_annotation/json_annotation.dart';


enum TimerStatus {
      @JsonValue(r'idle')
      idle(r'idle'),
      @JsonValue(r'running')
      running(r'running'),
      @JsonValue(r'paused')
      paused(r'paused'),
      @JsonValue(r'overtime')
      overtime(r'overtime'),
      @JsonValue(r'overtime_paused')
      overtimePaused(r'overtime_paused');

  const TimerStatus(this.value);

  final String value;

  @override
  String toString() => value;
}
