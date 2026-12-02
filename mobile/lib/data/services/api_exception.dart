/// Typed service errors — the only error shape the data services throw
/// for expected failures (mirrors web `src/services/errors.ts` ApiError).
///
/// Codes in use: 'unauthenticated', 'invalid', 'not-found', 'forbidden',
/// 'rate-limited'.
class ApiException implements Exception {
  final String code;
  final String message;

  const ApiException(this.code, this.message);

  @override
  String toString() => message;
}
