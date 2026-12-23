import 'dart:typed_data';

import 'package:dio/dio.dart';

import 'package:vipo/data/services/timer_stream_service.dart'
    show kTimerStreamPath;
import 'package:vipo/data/stream/line_decoder.dart';
import 'package:vipo/data/stream/timer_stream_transport.dart';

/// SSE connection to `GET /v2/timer/stream` over a [Dio] instance.
///
/// Not the generated `TimerApi`: the dart-dio request/response model cannot
/// represent a connection that pushes many events over time, and the stream
/// endpoint is out of the OpenAPI spec in perpetuity (contract §8.2).
/// Transport primitives only.
///
/// Wiring note: the [Dio] provided here must NOT carry a short
/// `receiveTimeout` (see `AppDeps`, sub-plan 03 — SSE bodies stay quiet for
/// up to the 30 s ping ceiling by design; liveness is enforced by the
/// service's 60 s stream read timeout instead).
class DioTimerStreamTransport implements TimerStreamTransport {
  const DioTimerStreamTransport(this._dio);

  final Dio _dio;

  @override
  Future<Stream<String>> connect(Map<String, String> headers) async {
    final response = await _dio.get<ResponseBody>(
      kTimerStreamPath,
      options: Options(
        responseType: ResponseType.stream,
        headers: <String, dynamic>{
          'Accept': 'text/event-stream',
          ...headers,
        },
      ),
    );
    return _toLines(response.data!.stream);
  }

  Stream<String> _toLines(Stream<Uint8List> bytes) async* {
    final decoder = LineDecoder();
    await for (final chunk in bytes) {
      for (final line in decoder.addChunk(chunk)) {
        yield line;
      }
    }
    for (final line in decoder.finalize()) {
      yield line;
    }
  }
}
