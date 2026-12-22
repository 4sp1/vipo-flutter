/// Server-owned phase status of the global v2 pomodoro loop.
enum TimerStatus {
  idle,
  running,
  paused,
  overtime,
  overtimePaused,
}
