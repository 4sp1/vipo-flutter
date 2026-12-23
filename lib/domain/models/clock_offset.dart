/// Per-event clock calibration from the v2 timer stream (vipo-go
/// `docs/client-contract.md` §3.3): from every received event (state or
/// ping), compute `offset = server_time − local_receipt_time` and render
/// `server_now = local_now − offset`. Only deltas against the calibrated
/// server clock are trusted; the local absolute clock never produces
/// countdown numbers.
class ClockOffset {
  const ClockOffset(this.value);

  /// Derives calibration from one event's server timestamp and the wall time
  /// it was received. Second-level precision (§3.1/§6): receipt sub-seconds
  /// are floored so a same-second receipt yields `Duration.zero`.
  factory ClockOffset.from({
    required DateTime serverTime,
    required DateTime localReceiptTime,
  }) {
    var receipt = localReceiptTime.toUtc();
    if (receipt.millisecond != 0 || receipt.microsecond != 0) {
      receipt = receipt.subtract(
        Duration(
          milliseconds: receipt.millisecond,
          microseconds: receipt.microsecond,
        ),
      );
    }
    return ClockOffset(serverTime.difference(receipt));
  }

  final Duration value;

  /// Server-known time as rendered at [localNow] by this calibration.
  DateTime serverNow(DateTime localNow) => localNow.subtract(value);

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ClockOffset && other.value == value;

  @override
  int get hashCode => value.hashCode;

  @override
  String toString() => 'ClockOffset($value)';
}
