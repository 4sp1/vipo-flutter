import 'package:flutter_test/flutter_test.dart';
import 'package:vipo/domain/models/clock_offset.dart';

final t0 = DateTime.parse('2026-12-22T10:00:00Z');
final t1 = DateTime.parse('2026-12-22T10:00:20Z');

void main() {
  test('offset is server_time − local_receipt_time (positive when the server is ahead)', () {
    final offset = ClockOffset.from(serverTime: t1, localReceiptTime: t0);
    expect(offset.value, const Duration(seconds: 20));
  });

  test('server_now renders local_now − offset (contract §3.3)', () {
    final offset = ClockOffset.from(
      serverTime: DateTime.parse('2026-12-22T10:01:00Z'),
      localReceiptTime: DateTime.parse('2026-12-22T10:01:30Z'),
    );
    // The server clock trails the local clock by 30 s in this scenario: the
    // sign convention offset = server − receipt makes the offset negative,
    // and server_now = local_now − offset renders 30 s into the future.
    final serverNow = offset.serverNow(
      DateTime.parse('2026-12-22T12:00:00Z'),
    );
    expect(serverNow, DateTime.parse('2026-12-22T12:00:30Z'));
  });

  test('zero-offset renders server_now == local_now', () {
    final offset = ClockOffset.from(serverTime: t0, localReceiptTime: t0);
    expect(offset.value, Duration.zero);
    expect(offset.serverNow(t0), t0);
  });

  test('second-level precision: sub-second receipt differences are ignored',
      () {
    // The server truncates all wire time to whole seconds (§3.1); calibration
    // must beat 1 s, not chase milliseconds. A receipt within the same second
    // of the server timestamp keeps a zero offset.
    final offset = ClockOffset.from(
      serverTime: DateTime.parse('2026-12-22T10:00:00Z'),
      localReceiptTime: DateTime.parse('2026-12-22T10:00:00.400Z'),
    );
    expect(offset.value, Duration.zero);
  });

  test('equality is value-based, manual style (association: fact_tuple.dart)',
      () {
    final a = ClockOffset.from(serverTime: t1, localReceiptTime: t0);
    final b = ClockOffset.from(serverTime: t1, localReceiptTime: t0);
    final c = ClockOffset.from(serverTime: t0, localReceiptTime: t0);
    expect(a, equals(b));
    expect(a, isNot(equals(c)));
  });
}
