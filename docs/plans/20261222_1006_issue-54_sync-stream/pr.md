# feat: v2 sync/stream client — SSE parser, stream service, staleness repository

Implements `docs/issues/54.md`; sub-plans in
`docs/plans/20261222_1006_issue-54_sync-stream/`.

## Summary

Issue #53 gave the client the v2 fact tuple (#53 PR); nothing consumed it
yet. This PR builds the sync/stream path the contract requires for the
client to receive server-owned timer truth: a hand-written SSE client for
`GET /v2/timer/stream` (out of `openapi.json` in perpetuity per contract
§8.2), per-event clock calibration, and a `TimerRepository` enforcing the
contracted staleness rule with a `GET /v2/timer/state` poll fallback.
The wiring-now scope stops at `AppDeps`: the repository is constructed
and exposed but never started, because stream lifecycle ownership is
#55's (per the #55 amendment). No BLoC or UI changes yet — consumption of
the repository is the #55 follow-up.

## Changes

- `lib/data/stream/sse_parser.dart` (new): pure `SseFrame` + incremental
  `SseParser` — `event:` name + `data:` payload per frame, `: heartbeat`
  comment lines dropped (§2.3), unknown fields (`id:`, `retry:`) ignored
  because any server feature must land in the contract doc first (§8.2).
- `lib/domain/models/clock_offset.dart` (new): `ClockOffset` calibration
  per §3.3 — `offset = server_time − local_receipt_time`,
  `server_now = local_now − offset`, second-level precision.
- `lib/data/stream/line_decoder.dart` (new): UTF-8 byte chunks → SSE
  lines, buffering across chunk boundaries, malformed-UTF-8 tolerant.
- `lib/data/stream/authorization.dart` (new): `AuthorizationTokenProvider`
  bearer boundary, `NoAuthorizationTokenProvider` off by default;
  `FixedAuthorizationTokenProvider` for opt-in `VIPD_TOKEN` deployments.
  401 is reconnectable, never fatal (§8.4, tracks open 4sp1/vipo-go#35).
- `lib/data/stream/timer_stream_transport.dart` (new): transport seam —
  `connect(headers) -> Stream<String>` of lines, so every stream behavior
  tests against fakes without a live server.
- `lib/data/services/timer_stream_service.dart` (new): decodes frames
  into sealed `TimerStateEvent` (mapped `FactTuple`, "entire truth, no
  merge") / `TimerPingEvent` (calibration refresher) events over a
  broadcast stream; persistent reconnect loop (§5: first `event: state`
  after reconnect is the whole sync — no replay, no `Last-Event-ID`, no
  backoff), read timeout 2× the 30 s ping ceiling (`kTimerStreamReadTimeout`
  = 60 s; the ~20 s observed interval is never hardcoded), bearer on every
  reconnect handshake (§8.4).
- `lib/data/stream/dio_timer_stream_transport.dart` (new): the transport
  over a `Dio` — streaming GET with `Accept: text/event-stream`,
  `ResponseBody.stream` → `LineDecoder` lines. Deliberately not the
  generated `TimerApi` (dart-dio's request/response model cannot express
  a many-events-per-connection stream).
- `lib/data/services/timer_service.dart` (new): thin stateless snapshot
  wrapper over the generated `TimerApi.getTimerState` → `FactTuple`;
  `DioException` propagates untouched (repository normalizes).
- `lib/repositories/timer_repository.dart` (new): the only class the
  future v2 `TimerBloc` (#55) will consume. `start()`/`stop()` lifecycle
  seam; broadcast events `TimerFactUpdate` (`origin: stream |
  stalenessPoll`) / `TimerSyncFailureEvent`. Staleness rule (§8.1): more
  than 60 s with neither state nor ping while non-idle → poll
  `GET /v2/timer/state`; idle exempt; repeats gated to at most one poll
  per threshold; any stream event re-arms the window.
- `lib/domain/result.dart`: adds `TimerRetrievalFailure` (parity with the
  other domain failures; the repository surfaces failures as events for
  now, the exception becomes code-complete with #55's command-facing
  `Result<>` calls).
- `lib/di.dart`: `AppDeps` builds the v2 chain — its own `Dio` without
  `receiveTimeout` (SSE quiet windows up to the ceiling would otherwise
  abort the stream on first silence), `DioTimerStreamTransport` →
  `TimerStreamService`, `TimerService`, `TimerRepository` exposed via
  `timerRepository`; `dispose()` calls `repository.stop()`. Repository
  starts idle: construction connects to nothing, so the whole-graph smoke
  test stays network-free.
- Tests: `sse_parser_test`, `clock_offset_test`, `line_decoder_test`,
  `authorization_test`, `timer_stream_service_test` (13 tests: mapping,
  heartbeats, unknown events, reconnect-resync, header hygiene, bearer
  injection, read timeout, ping reset, disconnect), 
  `dio_timer_stream_transport_test`, `timer_service_test`,
  `timer_repository_test` (7 tests), `result_test` and `di_test`
  additions.
- `deviations.md` (new): plan deviations recorded — four self-
  contradictory test bugs in sub-plan 01 (kept the plan's parser verbatim,
  fixed the tests), the `Stream.timeout` → explicit re-armed `Timer`
  swap for read liveness (`.timeout` deadlocks under `fakeAsync`), and
  real-async test cadences with short injected intervals instead of fake
  clocks.

## Verification

`flutter analyze` clean; `flutter test` all 185 tests pass, zero live
HTTP (mocked transports/APIs throughout; only smoke tests instantiate
`AppDeps`/`VipoApi` and make no calls). Contract behaviors pinned by
tests: reconnect-on-close with entire-replacement sync, no
`Last-Event-ID`/`Replay-Since` headers ever, bearer on every handshake,
silence-past-60 s polls while silence-inside does not, idle exemption,
failed polls never replace the last good tuple, repository idle until
`start()`.

## Deliberately open

- No lifecycle owner: nobody calls `TimerRepository.start()` in this PR;
  connect/dispose ownership transfers to the v2 `TimerBloc` in #55
  (see the issue #55 amendment).
- No BLoC, no UI: timers still run on local state until #55 wires the
  repository into a bloc and the screens render server truth.
- `TimerService` (snapshot) is command-free by design; start/pause/
  resume/stop/cancel surface in #55.
- Optional: a two-minute manual live-server check is documented in the
  sub-plan 03 appendix (scratch script, never committed).
