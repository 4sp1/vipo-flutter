import 'dart:convert';

/// Converts a server response body's UTF-8 byte chunks into SSE lines
/// (trailing newline stripped). SSE frames are line-oriented (contract §2.3),
/// so the transport hands these lines to `SseParser`; buffering across chunk
/// boundaries is the decoder's entire job.
class LineDecoder {
  final List<int> _pending = <int>[];

  /// Adds one received byte chunk and returns every line completed by it.
  List<String> addChunk(List<int> chunk) {
    _pending.addAll(chunk);
    final lines = <String>[];
    var index = _pending.indexOf(10); // '\n'
    while (index != -1) {
      lines.add(
        utf8.decode(_pending.sublist(0, index), allowMalformed: true),
      );
      _pending.removeRange(0, index + 1);
      index = _pending.indexOf(10);
    }
    return lines;
  }

  /// Flushes a final unterminated line; safe to call repeatedly (only the
  /// first call after pending bytes returns content).
  List<String> finalize() {
    if (_pending.isEmpty) {
      return const <String>[];
    }
    final line = utf8.decode(_pending, allowMalformed: true);
    _pending.clear();
    return <String>[line];
  }
}
