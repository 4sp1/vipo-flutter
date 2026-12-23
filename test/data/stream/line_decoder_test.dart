import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:vipo/data/stream/line_decoder.dart';

void main() {
  test('whole packets decode directly into lines', () {
    final decoder = LineDecoder();
    expect(
      decoder.addChunk(utf8.encode('event: state\ndata: x\n\n')),
      const ['event: state', 'data: x', ''],
    );
  });

  test('a partial line is buffered and completed by the next chunk', () {
    final decoder = LineDecoder();
    expect(decoder.addChunk(utf8.encode('event: stat')), isEmpty);
    expect(
      decoder.addChunk(utf8.encode('e\ndata: y\n')),
      const ['event: state', 'data: y'],
    );
  });

  test('multi-line data survives a chunk boundary mid-line', () {
    final decoder = LineDecoder();
    expect(decoder.addChunk(utf8.encode('data: lin')), isEmpty);
    expect(decoder.addChunk(utf8.encode('e1\ndata: lin')), const [
      'data: line1',
    ]);
    expect(
      decoder.addChunk(utf8.encode('e2\n')),
      const ['data: line2'],
    );
  });

  test('blank lines are emitted as empty strings', () {
    final decoder = LineDecoder();
    expect(decoder.addChunk(utf8.encode('\n\n')), const ['', '']);
  });

  test('a chunk containing NUL-free invalid UTF-8 does not crash', () {
    final decoder = LineDecoder();
    expect(
      decoder.addChunk([0x66, 0x6f, 0x0a]), // 'f', 'o', '\n'
      const ['fo'],
    );
  });

  test('finalize flushes a trailing line that lacked its newline', () {
    final decoder = LineDecoder();
    expect(decoder.addChunk(utf8.encode('event: ping\n')), const [
      'event: ping',
    ]);
    expect(decoder.addChunk(utf8.encode('data: {"server_time":"x"}')),
        const []);
    expect(decoder.finalize(),
        const ['data: {"server_time":"x"}']);
    expect(decoder.finalize(), isEmpty);
  });
}
