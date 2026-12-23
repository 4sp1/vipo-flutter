import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:vipo/data/stream/dio_timer_stream_transport.dart';

class _MockDio extends Mock implements Dio {}

void main() {
  test('opens a streaming GET with SSE headers and decodes lines', () async {
    final dio = _MockDio();
    final body = ResponseBody(
      _streamOf([
        Uint8List.fromList(utf8.encode('event: state\n')),
        Uint8List.fromList(utf8.encode('data: {"status":"idle"}\n\n')),
      ]),
      200,
    );
    when(() => dio.get<ResponseBody>(
          any(),
          options: any(named: 'options'),
        )).thenAnswer((_) async {
      return Response<ResponseBody>(
        data: body,
        statusCode: 200,
        requestOptions: RequestOptions(path: '/v2/timer/stream'),
      );
    });

    final transport = DioTimerStreamTransport(dio);
    final lines = await transport.connect(
      const {'Authorization': 'Bearer t'},
    );

    await expectLater(
      lines,
      emitsInOrder(const ['event: state', 'data: {"status":"idle"}', '']),
    );
    final options = verify(() => dio.get<ResponseBody>(
          any(),
          options: captureAny(named: 'options', that: isA<Options>()),
        )).captured.single as Options;
    expect(options.responseType, ResponseType.stream);
    expect(options.headers!['Accept'], 'text/event-stream');
    expect(options.headers!['Authorization'], 'Bearer t');
  });

  test('default configuration requests no Authorization header', () async {
    final dio = _MockDio();
    final body = ResponseBody(_streamOf(const []), 200);
    when(() => dio.get<ResponseBody>(
          any(),
          options: any(named: 'options'),
        )).thenAnswer((_) async => Response<ResponseBody>(
              data: body,
              statusCode: 200,
              requestOptions: RequestOptions(path: '/v2/timer/stream'),
            ));

    final transport = DioTimerStreamTransport(dio);
    final lines = await transport.connect(const {});
    await expectLater(lines, emitsDone);
    final options = verify(() => dio.get<ResponseBody>(
          any(),
          options: captureAny(named: 'options', that: isA<Options>()),
        )).captured.single as Options;
    expect(options.headers!.containsKey('Authorization'), isFalse);
  });
}

Stream<Uint8List> _streamOf(List<Uint8List> chunks) =>
    Stream<Uint8List>.fromIterable(chunks);
