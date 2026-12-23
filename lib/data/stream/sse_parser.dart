/// One complete SSE event, de-framed per the vipo-go `docs/client-contract.md`
/// §2.3 (`event:` name + `data:` payload). `event` carries the raw name
/// (`state` / `ping` at the time of writing); mapping to domain types is the
/// caller's job.
class SseFrame {
  const SseFrame({required this.event, required this.data});

  final String event;
  final String data;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SseFrame && other.event == event && other.data == data;

  @override
  int get hashCode => Object.hash(event, data);

  @override
  String toString() => 'SseFrame(event: $event, data: $data)';
}

/// Incremental parser for the server's SSE line stream.
///
/// Contract facts baked in (client-contract §2.3, `019d4321`):
/// - The server emits only `event: state`, `event: ping`, and `: heartbeat`
///   comment lines. Comment lines are dropped here.
/// - There are no `id:` lines and no `Retry:` field; neither is
///   interpreted — unrecognized field lines are ignored silently, because
///   any new server-side feature must land in the contract doc first (§8.2).
/// - No `Last-Event-ID` / replay logic exists client-side (sub-plan 02).
class SseParser {
  String? _event;
  final List<String> _dataLines = <String>[];

  /// Feeds one transported line (trailing newline already removed by the
  /// transport; a carriage return is stripped here). Returns a completed
  /// [SseFrame] when a blank line terminates an event, otherwise null.
  SseFrame? addLine(String rawLine) {
    var line = rawLine;
    if (line.endsWith('\r')) {
      line = line.substring(0, line.length - 1);
    }

    if (line.startsWith(':')) {
      return null; // ': heartbeat' comments (§2.3)
    }
    if (line.startsWith('event:')) {
      _event = _fieldValue(line, 6);
      return null;
    }
    if (line.startsWith('data:')) {
      _dataLines.add(_fieldValue(line, 5));
      return null;
    }

    if (line.isEmpty) {
      final event = _event;
      final data = List<String>.from(_dataLines);
      _event = null;
      _dataLines.clear();
      if (event == null || data.isEmpty) {
        return null;
      }
      return SseFrame(event: event, data: data.join('\n'));
    }

    return null; // 'id:' / 'retry:' / unknown fields are deliberately unused
  }

  static String _fieldValue(String line, int prefixLength) {
    var value = line.substring(prefixLength);
    if (value.startsWith(' ')) {
      value = value.substring(1);
    }
    return value;
  }
}
