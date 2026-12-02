import 'package:flutter_test/flutter_test.dart';
import 'package:neighbor_mart/data/services/speech_service.dart';

/// Voice-input error copy (1.0.0+7 hardening): the three failure
/// kinds a user can actually hit must land on three different,
/// specific messages — permission problems point at the app
/// settings, a phone without a speech service is told honestly
/// that voice cannot work there, and only true unknowns fall back
/// to the generic line.
void main() {
  group('SpeechService.friendlyError', () {
    test('permission errors point at the app settings', () {
      for (final raw in [
        'error_permission',
        'not-allowed',
        'Speech recognition permission denied',
      ]) {
        expect(
          SpeechService.friendlyError(raw),
          SpeechService.permissionMessage,
          reason: raw,
        );
      }
      expect(
        SpeechService.permissionMessage.toLowerCase(),
        contains('settings'),
      );
    });

    test('missing speech service errors say voice is unavailable', () {
      for (final raw in [
        'error_recognition_not_available',
        'Recognition service not available',
        'error_language_unavailable',
        'no recognition service found',
      ]) {
        expect(
          SpeechService.friendlyError(raw),
          SpeechService.unavailableMessage,
          reason: raw,
        );
      }
      expect(
        SpeechService.unavailableMessage.toLowerCase(),
        contains('not available'),
      );
      expect(
        SpeechService.unavailableMessage.toLowerCase(),
        contains('typing works fully'),
      );
    });

    test('other errors fall back to the generic message', () {
      for (final raw in [
        'error_network',
        'error_no_match',
        'error_speech_timeout',
        'something entirely unexpected',
      ]) {
        expect(
          SpeechService.friendlyError(raw),
          SpeechService.genericMessage,
          reason: raw,
        );
      }
    });

    test('the three messages are distinct', () {
      expect({
        SpeechService.permissionMessage,
        SpeechService.unavailableMessage,
        SpeechService.genericMessage,
      }, hasLength(3));
    });
  });
}
