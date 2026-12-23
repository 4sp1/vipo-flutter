/// Bearer-token boundary for every v2 request, including the SSE handshake
/// (vipo-go `docs/client-contract.md` §8.4 — 4sp1/vipo-go#35 is still open).
///
/// The server's best-guess shape is an opt-in token (`VIPD_TOKEN` →
/// `Authorization: Bearer`, off by default); auth rejection (`401`) and an
/// auth-closed stream are reconnectable conditions, never fatal — that
/// treatment lives in the service (sub-plan 02, stream) and the repository
/// (sub-plan 03, snapshot poll), not here. Building behind this interface
/// means #35 landing is a config change, not a refactor.
abstract interface class AuthorizationTokenProvider {
  /// The bearer token to inject, or null for no `Authorization` header.
  String? get token;
}

/// The default: sends no auth header at all (contract: unauthenticated is
/// the norm through the current major).
class NoAuthorizationTokenProvider implements AuthorizationTokenProvider {
  const NoAuthorizationTokenProvider();

  @override
  String? get token => null;
}

/// A provider returning one fixed value. Deployment wiring (e.g. an env or
/// settings-backed provider) can implement [AuthorizationTokenProvider] the
/// same way and needs no code change elsewhere.
class FixedAuthorizationTokenProvider implements AuthorizationTokenProvider {
  const FixedAuthorizationTokenProvider(this._token);

  final String _token;

  @override
  String? get token => _token;
}
