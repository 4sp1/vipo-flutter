import 'dart:async';
import 'dart:convert';

import 'package:vipo/data/api/src/model/timer_state.dart' as api;
import 'package:vipo/data/stream/authorization.dart';
import 'package:vipo/data/stream/sse_parser.dart';
import 'package:vipo/data/stream/timer_stream_transport.dart';
import 'package:vipo/domain/mappers/fact_tuple_mapper.dart';
import 'package:vipo/domain/models/clock_offset.dart';
import 'package:vipo/domain/models/fact_tuple.dart';

/// One decoded event from `GET /v2/timer/stream`. Every variant carries the
/// calibration derived at receipt time (contract §3.3); consumers render
/// `server_now = local_now − clockOffset` and never trust the local clock.
sealed class TimerStreamEvent {
  const TimerStreamEvent();

  /// Server-side timestamp the event was derived from.
  DateTime get serverTime;

  /// `server_time − local_receipt_time` for this event (floor to seconds).
  Duration get clockOffset;
}

final class TimerStateEvent extends TimerStreamEvent {
  const TimerStateEvent({required this.tuple, required this.clockOffset});

  /// The full fact tuple (§3.1): each state event is the entire truth —
  /// there is no merge, no diffing, no accumulation anywhere downstream.
  final FactTuple tuple;

  @override
  DateTime get serverTime => tuple.serverTime;

  @override
  final Duration clockOffset;
}

final class TimerPingEvent extends TimerStreamEvent {
  const TimerPingEvent({
    required this.serverTimeOf,
    required this.clockOffset,
  });

  final DateTime serverTimeOf;

  @override
  DateTime get serverTime => serverTimeOf;

  @override
  final Duration clockOffset;
}

const kTimerStreamPath = '/v2/timer/stream';

/// Hand-written SSE client for `GET /v2/timer/stream` (vipo-go
/// `docs/client-contract.md` §2.3; the doc wins over the spec for the
/// stream, contract ledger §8.2).
///
/// Single-injected-transport construction: [transport] is required so every
/// behavior here tests without a live server. The default [clock] is the
/// receipt wall clock; tests inject a fixed one.
class TimerStreamService {
  TimerStreamService({
    required TimerStreamTransport transport,
    this.tokenProvider = const NoAuthorizationTokenProvider(),
    DateTime Function()? clock,
  })  : _transport = transport,
        _clock = clock ?? DateTime.now;

  final TimerStreamTransport _transport;
  final AuthorizationTokenProvider tokenProvider;
  final DateTime Function() _clock;

  final _events =
      StreamController<TimerStreamEvent>.broadcast();

  /// Subscribe BEFORE [connect] — the first `event: state` after connect is
  /// the entire sync (§5.2) and must not be missed.
  Stream<TimerStreamEvent> get events => _events.stream;

  bool _connected = false;
  bool get isConnected => _connected;

  /// Opens one connection and starts forwarding mapped events. Single
  /// connection per service in this task; the persistent reconnect loop and
  /// read-timeout disconnect detection land in the follow-up task of this
  /// sub-plan.
  Future<void> connect() async {
    if (_connected) {
      return;
    }
    _connected = true;

    final headers = <String, String>{
      if (tokenProvider.token != null)
        'Authorization': 'Bearer ${tokenProvider.token}',
    };
    final lines = await _transport.connect(headers);
    unawaited(_forward(lines));
  }

  Future<void> _forward(Stream<String> lines) async {
    final parser = SseParser();
    await for (final line in lines) {
      if (!_connected) {
        break;
      }
      final frame = parser.addLine(line);
      if (frame == null) {
        continue;
      }
      final event = _mapFrame(frame);
      if (event != null) {
        _events.add(event);
      }
    }
  }

  /// Stops forwarding. The current connection ends at the transport stream's
  /// natural end; no further events are forwarded either way.
  Future<void> disconnect() async {
    _connected = false;
  }

  /// Same as [disconnect], plus closing the event channel permanently.
  Future<void> dispose() async {
    _connected = false;
    await _events.close();
  }

  TimerStreamEvent? _mapFrame(SseFrame frame) {
    final receiptTime = _clock();
    switch (frame.event) {
      case 'state':
        final state =
            api.TimerState.fromJson(jsonDecode(frame.data) as Map<String, dynamic>);
        final tuple = toFactTuple(state);
        return TimerStateEvent(
          tuple: tuple,
          clockOffset:
              ClockOffset.from(
                serverTime: tuple.serverTime,
                localReceiptTime: receiptTime,
              ).value,
        );
      case 'ping':
        final payload = jsonDecode(frame.data) as Map<String, dynamic>;
        final serverTime = DateTime.parse(payload['server_time'] as String);
        return TimerPingEvent(
          serverTimeOf: serverTime,
          clockOffset:
              ClockOffset.from(
                serverTime: serverTime,
                localReceiptTime: receiptTime,
              ).value,
        );
      default:
        return null;
    }
  }
}
