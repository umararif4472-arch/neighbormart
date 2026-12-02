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
      'Microphone permission is off — allow it in the app settings to '
      'use voice, or just type what you need.';
  static const unavailableMessage =
      'Voice input is not available on this phone — it needs the '
      "phone's speech service (the Google app). Typing works fully.";
  static const genericMessage =
      'Voice input ran into a problem — typing works just as well.';

  /// Maps a raw recognizer error to specific, helpful copy:
  /// permission problems point at the app settings, a missing speech
  /// service says so honestly (no setting on our side can fix that),
  /// and everything else falls back to the generic line.
  static String friendlyError(String raw) {
    final e = raw.toLowerCase();
    if (e.contains('error_permission') ||
        e.contains('not-allowed') ||
        e.contains('not_allowed') ||
        e.contains('permission')) {
      return permissionMessage;
    }
    if (e.contains('not_available') ||
        e.contains('not available') ||
        e.contains('unavailable') ||
        e.contains('no recognition') ||
        e.contains('language_not_supported')) {
      return unavailableMessage;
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
      // A false return is the plugin's "no speech recognition on
      // this device" signal — say that, not a generic failure.
      if (!_initialized) onError(unavailableMessage);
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
    } catch (e) {
      // A listen() throw can still be a permission problem (the
      // platform raises it as an exception, not an onError event) —
      // route it through the same mapping instead of always landing
      // on the generic line.
      _errorSink?.call(friendlyError(e.toString()));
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
