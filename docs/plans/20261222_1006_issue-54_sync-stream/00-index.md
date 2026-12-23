# v2 sync/stream client (#54) — Index

**Issue:** docs/issues/54.md

Sub-plans (execution order):

- [ ] 01-sse-parser — pure SSE frame parser (`event: state`, `event: ping`, `: heartbeat` comments) + per-event clock-calibration helpers
- [ ] 02-stream-client — hand-written `TimerStreamService` (transport injection, read-timeout disconnect, reconnect resync, bearer boundary) + `DioTimerStreamTransport`
- [ ] 03-staleness-repo — `TimerRetrievalFailure`, `TimerService` snapshot wrapper, `TimerRepository` (60 s staleness rule → `GET /v2/timer/state` poll), `AppDeps` + `di_test` wiring

Concurrent-eligible batches: none — `02` imports `01`'s parser and calibration helpers, `03` imports `02`'s service. Each sub-plan is the safe unit for one sequential session.

Why this order and split: the gate fired (each sub-plan alone estimates 600+ lines with full TDD code and commit steps). The boundaries follow the two failure modes the v2 contract separates (transport liveness vs. staleness): `01` is pure-function territory with zero transport concepts, `02` owns the connection and the auth boundary against the upstream client-contract §2.3/§5/§8.4, `03` owns the contracted 60 s staleness bound (§8.1) plus repository/result conventions and the approved wiring-now scope. No BLoC and no screen work here — that is #55, per the #55 amendment recording lifecycle-ownership transfer.
