import 'package:speech_to_text/speech_to_text.dart';

/// Lean, UI-safe wrapper over [SpeechToText] for the AI search and
/// advisor voice inputs (the Flutter mirror of the web's Web Speech
/// usage).
///
/// Voice audio is never recorded to storage — the plugin's `listen()`
/// streams recognition only, and all this wrapper hands back is the
/// transcript text. Nothing here throws to the UI: failures are
/// reported through the `onError` sink given to [initialize] (or
/// [start]) and boolean results.
class SpeechService {
  SpeechService({SpeechToText? stt}) : _stt = stt ?? SpeechToText();

  final SpeechToText _stt;
  bool _initialized = false;
  void Function(String errorMsg)? _errorSink;

  bool get isListening => _stt.isListening;

  static const permissionMessage =
      'Microphone permission was denied. You can allow it in Settings — '
      'or just type what you need.';
  static const genericMessage =
      'Voice input ran into a problem — typing works just as well.';

  /// Maps a raw recognizer error to the friendly copy the web uses.
  static String friendlyError(String raw) {
    final e = raw.toLowerCase();
    if (e.contains('error_permission') ||
        e.contains('not-allowed') ||
        e.contains('not_allowed') ||
        e.contains('permission')) {
      return permissionMessage;
    }
    return genericMessage;
  }

  /// Prepares the recognizer. Returns false (and reports through
  /// [onError]) when speech recognition is unavailable on the device.
  Future<bool> initialize({
    required void Function(String errorMsg) onError,
  }) async {
    _errorSink = onError;
    if (_initialized) return true;
    try {
      _initialized = await _stt.initialize(
        onError: (error) => onError(friendlyError(error.errorMsg)),
        onStatus: (_) {},
      );
      if (!_initialized) onError(genericMessage);
      return _initialized;
    } catch (_) {
      _initialized = false;
      onError(genericMessage);
      return false;
    }
  }

  /// Starts listening; recognized words (partial and final) stream to
  /// [onResult]. Never throws — a failed start reports via the error
  /// sink captured by [initialize] and simply does not listen.
  Future<void> start({
    required void Function(String words) onResult,
    String localeId = 'ur_PK',
  }) async {
    try {
      if (!_initialized) {
        final ok = await initialize(onError: _errorSink ?? (_) {});
        if (!ok) return;
      }
      if (_stt.isListening) await _stt.stop();
      await _stt.listen(
        onResult: (result) {
          if (result.recognizedWords.isNotEmpty) {
            onResult(result.recognizedWords);
          }
        },
        listenOptions: SpeechListenOptions(
          partialResults: true,
          listenMode: ListenMode.dictation,
          localeId: localeId,
        ),
      );
    } catch (_) {
      _errorSink?.call(genericMessage);
    }
  }

  Future<void> stop() async {
    try {
      await _stt.stop();
    } catch (_) {
      // Stopping is best-effort; the recognizer also ends on its own.
    }
  }

  /// Locale ids the device recognizer offers (e.g. 'ur_PK', 'en_PK').
  Future<List<String>> availableLocaleIds() async {
    try {
      if (!_initialized) {
        final ok = await initialize(onError: _errorSink ?? (_) {});
        if (!ok) return const [];
      }
      final locales = await _stt.locales();
      return locales.map((l) => l.localeId).toList();
    } catch (_) {
      return const [];
    }
  }
}
