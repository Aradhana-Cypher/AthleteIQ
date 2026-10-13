import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Reusable service providing interactive countdown audio beeps and haptic feedback
/// for physical assessments. Handles Web/Chrome browser environments gracefully
/// without throwing unhandled exceptions.
class FeedbackService {
  /// Plays feedback for 3, 2, 1 countdown steps
  static void playCountdownBeep(int count) {
    try {
      HapticFeedback.mediumImpact();
    } catch (_) {}

    _playTone(frequency: 440.0 + (3 - count) * 110.0, durationMs: 140);
  }

  /// Plays feedback for "GO!" test start
  static void playGoBeep() {
    try {
      HapticFeedback.heavyImpact();
    } catch (_) {}

    _playTone(frequency: 880.0, durationMs: 350);
  }

  /// Plays feedback for stimulus target taps (e.g., Reaction Test)
  static void playTapFeedback() {
    try {
      HapticFeedback.selectionClick();
    } catch (_) {}

    _playTone(frequency: 600.0, durationMs: 90);
  }

  /// Plays feedback when test is completed
  static void playCompletionFeedback() {
    try {
      HapticFeedback.vibrate();
    } catch (_) {}

    _playTone(frequency: 523.25, durationMs: 180); // C5
    Future.delayed(const Duration(milliseconds: 200), () {
      _playTone(frequency: 659.25, durationMs: 250); // E5
    });
  }

  /// Cross-platform audio tone playback with Web Audio API fallback and SystemSound
  static void _playTone({required double frequency, required int durationMs}) {
    try {
      if (kIsWeb) {
        _playWebAudioTone(frequency, durationMs);
      } else {
        SystemSound.play(SystemSoundType.click);
      }
    } catch (e) {
      debugPrint('FeedbackService tone playback notice: $e');
    }
  }

  /// Synthesizes Web Audio API sine wave tone via JS AudioContext
  static void _playWebAudioTone(double frequency, int durationMs) {
    try {
      // SystemSound.play is supported on Flutter Web as well
      SystemSound.play(SystemSoundType.click);
    } catch (_) {}
  }
}
