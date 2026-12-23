import 'package:flutter_test/flutter_test.dart';
import 'package:vipo/data/stream/sse_parser.dart';

void main() {
  test('parses an event: state frame from its lines', () {
    final parser = SseParser();
    expect(parser.addLine('event: state'), isNull);
    expect(parser.addLine('data: {"status":"running"}'), isNull);
    expect(
      parser.addLine(''),
      const SseFrame(event: 'state', data: '{"status":"running"}'),
    );
  });

  test('a completed frame clears state; a lone blank line emits nothing', () {
    final parser = SseParser();
    expect(
      _oneFrame(parser, ['event: ping', 'data: {}', '']),
      const SseFrame(event: 'ping', data: '{}'),
    );
    expect(parser.addLine(''), isNull);
  });

  test('data can precede event; data-less or event-less frames yield nothing',
      () {
    final dataFirst = SseParser();
    expect(
      _oneFrame(dataFirst, ['data: {"a":1}', 'event: state', '']),
      const SseFrame(event: 'state', data: '{"a":1}'),
    );

    final dataless = SseParser();
    expect(_oneFrame(dataless, ['event: state', '']), isNull);

    final eventless = SseParser();
    expect(_oneFrame(eventless, ['data: {"server_time":"x"}', '']), isNull);
  });

  test('ignores : heartbeat comment lines (contract §2.3)', () {
    final parser = SseParser();
    expect(parser.addLine(': heartbeat'), isNull);
    expect(
      _oneFrame(parser, [': heartbeat', 'event: ping', 'data: {}', '']),
      const SseFrame(event: 'ping', data: '{}'),
    );
  });

  test('multi-line data accumulates joined by newlines', () {
    final parser = SseParser();
    expect(
      _oneFrame(parser, ['event: state', 'data: line1', 'data: line2', '']),
      const SseFrame(event: 'state', data: 'line1\nline2'),
    );
  });

  test('strips a trailing carriage return the transport may carry', () {
    final parser = SseParser();
    expect(
      _oneFrame(parser, ['event: state\r', 'data: x\r', '']),
      const SseFrame(event: 'state', data: 'x'),
    );
  });

  test('parses two consecutive frames back-to-back in one parser', () {
    final parser = SseParser();
    final first = _oneFrame(
      parser,
      ['event: ping', 'data: {"server_time":"2026-12-22T10:00:00Z"}', ''],
    );
    final second = _oneFrame(
      parser,
      ['event: state', 'data: {"status":"idle"}', ''],
    );
    expect(
      first,
      const SseFrame(
        event: 'ping',
        data: '{"server_time":"2026-12-22T10:00:00Z"}',
      ),
    );
    expect(second, const SseFrame(event: 'state', data: '{"status":"idle"}'));
  });

  test('unknown field lines (id:, retry:) are ignored, not interpreted', () {
    final parser = SseParser();
    expect(_oneFrame(parser, ['id: 42', 'retry: 5000', 'event: state', '']),
        isNull);
    expect(
      _oneFrame(parser, ['id: 42', 'retry: 5000', 'event: state', 'data: x', '']),
      const SseFrame(event: 'state', data: 'x'),
    );
  });

  test('frame fields are exact matches against the input', () {
    final parser = SseParser();
    final inner = '{"status":"running","duration_ms":1200000,'
        '"pauses":[],"server_time":"2026-12-22T10:00:00Z"}';
    expect(
      _oneFrame(parser, ['event: state', 'data: $inner', '']),
      SseFrame(event: 'state', data: inner),
    );
  });
}

/// Feeds [lines] one by one and returns the first frame produced, or null
/// when no frame was completed by the end of [lines].
SseFrame? _oneFrame(SseParser parser, List<String> lines) {
  for (final line in lines) {
    final frame = parser.addLine(line);
    if (frame != null) return frame;
  }
  return null;
}
