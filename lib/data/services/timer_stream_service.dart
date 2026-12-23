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

  /// `server_time − local_receipt_time` for this event, floor-to-second
  /// precision (contract §3.1/§6).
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
  const TimerPingEvent({required this.serverTimeOf, required this.clockOffset});

  /// The ping payload is exactly `{"server_time": "<RFC3339>"}` (§2.3).
  final DateTime serverTimeOf;

  @override
  DateTime get serverTime => serverTimeOf;

  @override
  final Duration clockOffset;
}

const kTimerStreamPath = '/v2/timer/stream';

/// Contracted ping cadence ceiling (§8.1): the server pings at least every
/// 30 s. This constant is the ceiling only — the observed ~20 s interval is a
/// server code constant that may change in any release and must never be
/// hardcoded clientside.
const kTimerStreamPingCeiling = Duration(seconds: 30);

/// Read timeout for liveness (§6/§8.1): ~2× the 30 s ceiling, not a multiple
/// of the apparent ping interval. Silence longer than this connection noise
/// means the stream is dead: tear down and reconnect.
const kTimerStreamReadTimeout = Duration(seconds: 60);

/// Hand-written SSE client for `GET /v2/timer/stream` (vipo-go
/// `docs/client-contract.md` §2.3; the doc wins over the spec for the
/// stream, §8.2). Reconnect policy is the contract's (§5): the first
/// `event: state` after a reconnect is the entire sync — no replay, no
/// `Last-Event-ID`, no retry accumulation, no backoff ladder.
class TimerStreamService {
  TimerStreamService({
    required TimerStreamTransport transport,
    this.tokenProvider = const NoAuthorizationTokenProvider(),
    this.readTimeout = kTimerStreamReadTimeout,
    DateTime Function()? clock,
  })  : _transport = transport,
        _clock = clock ?? DateTime.now;

  final TimerStreamTransport _transport;
  final AuthorizationTokenProvider tokenProvider;
  final DateTime Function() _clock;
  final Duration readTimeout;

  final _events = StreamController<TimerStreamEvent>.broadcast();

  /// Subscribe BEFORE [connect] — the first `event: state` after connect is
  /// the entire sync (§5.2) and must not be missed.
  Stream<TimerStreamEvent> get events => _events.stream;

  bool _connected = false;
  bool get isConnected => _connected;

  /// Starts the persistent stream loop. Every connection is opened with the
  /// same header set, produced once per loop iteration here so the optional
  /// bearer token rides on the handshake too (§8.4).
  Future<void> connect() async {
    if (_connected) {
      return;
    }
    _connected = true;
    unawaited(_runLoop());
  }

  /// Stops the loop. The current connection re-`await`s its natural end (its
  /// read timeout also bounds that at [readTimeout] worst case); no further
  /// reconnect happens after it.
  Future<void> disconnect() async {
    _connected = false;
  }

  /// Same as [disconnect], plus closing the event channel permanently.
  Future<void> dispose() async {
    _connected = false;
    await _events.close();
  }

  Future<void> _runLoop() async {
    while (_connected) {
      try {
        final headers = <String, String>{
          if (tokenProvider.token != null)
            'Authorization': 'Bearer ${tokenProvider.token}',
        };
        final lines = await _transport.connect(headers);
        await _consume(lines);
      } on Object {
        // Transport error, stream close, or read timeout. The contract (§5)
        // says reconnect unconditionally and immediately — no backoff, no
        // retry counter.
      }
    }
  }

  /// Consumes one connection until it closes, errors, or stays silent for
  /// [readTimeout] (§6/§8.1 liveness). Every received line re-arms the read
  /// timeout; silence past the ceiling completes this future and the loop
  /// reconnects.
  Future<void> _consume(Stream<String> lines) async {
    final done = Completer<void>();
    final parser = SseParser();
    Timer? readTimer;
    late StreamSubscription<String> subscription;
    var stale = false;

    void arm() {
      readTimer?.cancel();
      readTimer = Timer(readTimeout, () {
        stale = true;
        subscription.cancel();
        if (!done.isCompleted) {
          done.complete();
        }
      });
    }

    arm();
    subscription = lines.listen(
      (line) {
        arm();
        if (stale || !_connected) {
          return;
        }
        final frame = parser.addLine(line);
        if (frame == null) {
          return;
        }
        final event = _mapFrame(frame);
        if (event != null) {
          _events.add(event);
        }
      },
      onDone: () {
        readTimer?.cancel();
        if (!done.isCompleted) {
          done.complete();
        }
      },
      onError: (Object error) {
        readTimer?.cancel();
        if (!done.isCompleted) {
          done.complete();
        }
      },
    );

    try {
      await done.future;
    } finally {
      readTimer?.cancel();
      await subscription.cancel();
    }
  }

  TimerStreamEvent? _mapFrame(SseFrame frame) {
    final receiptTime = _clock();
    switch (frame.event) {
      case 'state':
        final state = api.TimerState.fromJson(
          jsonDecode(frame.data) as Map<String, dynamic>,
        );
        final tuple = toFactTuple(state);
        return TimerStateEvent(
          tuple: tuple,
          clockOffset: ClockOffset.from(
            serverTime: tuple.serverTime,
            localReceiptTime: receiptTime,
          ).value,
        );
      case 'ping':
        final payload = jsonDecode(frame.data) as Map<String, dynamic>;
        final serverTime = DateTime.parse(payload['server_time'] as String);
        return TimerPingEvent(
          serverTimeOf: serverTime,
          clockOffset: ClockOffset.from(
            serverTime: serverTime,
            localReceiptTime: receiptTime,
          ).value,
        );
      default:
        // Unknown event names are future server features (§2.3): ignore.
        return null;
    }
  }
}
