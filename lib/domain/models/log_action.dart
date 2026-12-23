/// Domain mirror of the API's `LogAction` enum, extended for v2.
///
/// Kept free of any `lib/data/api/` import so the domain layer
/// never depends on generated code.
///
/// The six v2 `session*` values mirror upstream
/// 4sp1/vipo-go `internal/domain/state/log/entry.go` @ 019d4321
/// (`ActionSessionStarted` … `ActionSessionAnnounced`, wire codes 16–21).
/// `unknown` labels the 7–15 landmine band and any unparseable wire value;
/// the literal wire text is preserved on `LogEntry.rawAction`.
enum LogAction {
  start,
  pause,
  resume,
  reset,
  expire,
  select,
  sessionStarted,
  sessionPaused,
  sessionResumed,
  sessionStopped,
  sessionCancelled,
  sessionAnnounced,
  unknown,
}
