# Deviations — issue-54 sync-stream

## 01-sse-parser

The sub-plan's Task 1 test file contained four self-contradictions with its
own parser implementation; the parser code was kept exactly as specified and
the tests were fixed instead:

1. `const SseFrame(event: 'state', data: inner)` — `inner` is a runtime
   string, not a constant; dropped the `const`.
2. `data: "{}"` inputs with `SseFrame(event: 'ping', data: '{}')`
   expectations — the parser does not unquote data; inputs changed to
   `data: {}`.
3. First test expected `parser.addLine('')` to be `isNull` — per the
   implementation (and the "emits at most one frame per blank line" rule) a
   terminating blank line emits the frame; expectation changed to the frame.
4. "unknown field lines" test expected a frame with `data: ''` for an
   event-only frame, but the "data-less frames yield nothing" test and the
   parser both make event-only frames emit nothing; expectation changed to
   `isNull` plus an added assertion that the frame does emit when a data
   line accompanies the ignored `id:`/`retry:` lines. Test count is
   unchanged (9).

## 02-stream-client

1. LineDecoder test "multi-line data survives a chunk boundary mid-line"
   expected the second chunk of `e1\ndata: lin` to emit nothing, but the
   `e1\n` in that chunk already completes `data: line1`; expectations
   rebalanced across the three chunks (impl unchanged).
2. TimerStreamService Task 3: the plan's `connect()` awaited the read loop,
   but every Task 3/4 test `await`s `connect()` expecting it to return once
   the connection is open. Split the line-forwarding into a fire-and-forget
   `_forward()` helper, matching the Task 4 rewrite's semantics.
3. `tokenProvider = tokenProvider` assignment tripped the
   `prefer_initializing_formals` lint; replaced with the initializing
   formal `this.tokenProvider` (same default value).
4. Test: `const FactTuple(..., serverTime: fixedReceipt)` is not a constant
   expression (`fixedReceipt` is a top-level runtime variable); dropped the
   `const`.

## 02-stream-client — Task 4 (persistent loop)

1. The plan's read-timeout via `lines.timeout(readTimeout)` deadlocks under
   `fakeAsync` (done events from the wrapping controller are not delivered
   when the fake clock advances, so the loop stalls). Replaced with an
   explicit read-timeout `Timer` re-armed on every received line
   (`_consume`), same contract semantics (§6/§8.1): reconnect on silence
   past `readTimeout`, immediate reconnect on close/error, no backoff.
2. The three timing tests (read timeout, ping reset, disconnect-stops-loop)
   therefore use real async with a short injected `readTimeout`
   (`TimerStreamService(readTimeout: ...)` parameter) instead of
   `fakeAsync` + the production 60 s constant. Connection-count,
   liveness-window, and reset semantics are verified identically.
3. The plan's Task 4 service rewrite omitted the
   `fact_tuple_mapper.dart` import while still calling `toFactTuple`;
   the import was added.
4. `dart:async` was missing from the plan's Task 3 test import list
   (`StreamController`); added.

## 02-stream-client — Task 5 (DioTimerStreamTransport)

1. dio 5.x `ResponseBody.stream` is typed `Stream<Uint8List>`, not
   `Stream<List<int>>`; the test fixture and `_toLines` signature were
   adjusted accordingly.
2. The mocktail `captureAny` inside both `when` and `verify` made
   `.captured` hold two entries (`.captured.single` failed); capturing
   happens only in `verify` now, with `any()` in `when`.

## 03-staleness-repo — Task 3 (TimerRepository)

1. Same fakeAsync stalling as sub-plan 02: the six staleness tests run
   real async instead, with short injected cadences
   (`stalenessCheckInterval: 50 ms`, `stalenessThreshold: 200 ms` in most
   tests) and a short injected `TimerStreamService.readTimeout` to keep
   the underlying stream loop quiet. Threshold/interval arithmetic kept
   strictly inside §8.1 bounds ("> 60 s" in production, scaled in tests).
2. `repository.start()` is followed by an explicit `await settle()` in the
   non-fakeAsync tests (the plan relied on fakeAsync microtask draining);
   every started repository/stream is stopped/disposed to avoid leaked
   pending timers between tests.
3. The ping-reset test's trailing wait was trimmed (250 ms → 150 ms):
   with reset-at-100 ms and threshold 200 ms the poll legitimately fires
   at 350 ms, so the plan's 60 s-margin comparison would have polled.
