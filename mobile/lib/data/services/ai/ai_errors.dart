/// Error shape shared by the AI services (port of web aiService.ts).
///
/// The only error type the AI boundary throws: callers switch on [code]
/// for behaviour and show [message] to the user. Pure logic — the model
/// call itself lives in another layer.
enum AiServiceErrorCode {
  rateLimited,
  unavailable,
  invalidResponse,
  appCheck,
  overloaded,
  unknown,
}

class AiServiceError implements Exception {
  final AiServiceErrorCode code;
  final String message;
  const AiServiceError(this.code, this.message);

  @override
  String toString() => message;
}
