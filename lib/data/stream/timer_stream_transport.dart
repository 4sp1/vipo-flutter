import 'dart:async';

/// One HTTP connection to `GET /v2/timer/stream`, represented as the stream of
/// response-body lines (newlines stripped, partial lines buffered by the
/// implementation — see `DioTimerStreamTransport`). Hand-written contract:
/// `/v2/timer/stream` stays out of `openapi.json` in perpetuity (§8.2), and a
/// dart-dio generated response model is single-shot while this endpoint emits
/// many events per connection — hence an explicit seam, so every stream
/// behavior is testable without a live server.
abstract interface class TimerStreamTransport {
  /// Opens the connection. [headers] carries the request headers already
  /// decided by the caller (notably the optional bearer `Authorization`).
  /// Completes when the HTTP request has been made; the returned stream ends
  /// when the connection closes or errors — that is the transport's entire
  /// error surface.
  Future<Stream<String>> connect(Map<String, String> headers);
}
