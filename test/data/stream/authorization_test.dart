import 'package:flutter_test/flutter_test.dart';
import 'package:vipo/data/stream/authorization.dart';

void main() {
  test('default provider yields null — no header ever (contract §8.4)', () {
    const provider = NoAuthorizationTokenProvider();
    expect(provider.token, isNull);
  });

  test('token provider returns the configured token string', () {
    const provider = FixedAuthorizationTokenProvider('secret-vipd-token');
    expect(provider.token, 'secret-vipd-token');
  });
}
