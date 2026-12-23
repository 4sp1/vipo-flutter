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
