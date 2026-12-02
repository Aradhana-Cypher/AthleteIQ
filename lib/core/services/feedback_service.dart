import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'audio_stub.dart' if (dart.library.js_interop) 'audio_web.dart';

/// Reusable service providing interactive countdown audio beeps and haptic feedback
/// for physical assessments. Handles Web/Chrome browser environments gracefully
/// without throwing unhandled exceptions.
class FeedbackService {
  static const MethodChannel _channel = MethodChannel('com.athleteiq/audio');

  /// Tracks the last requested tone parameters for diagnostics and unit testing
  @visibleForTesting
  static double? lastFrequency;
  @visibleForTesting
  static int? lastDurationMs;
  @visibleForTesting
  static String? lastEventType;

  /// Plays feedback for 3, 2, 1 countdown steps with ascending distinct pitch
  ///   - Count 3: 440 Hz (140 ms)
  ///   - Count 2: 550 Hz (140 ms)
  ///   - Count 1: 660 Hz (140 ms)
  static void playCountdownBeep(int count) {
    try {
      HapticFeedback.mediumImpact();
    } catch (_) {}

    lastEventType = 'countdown_$count';
    final freq = 440.0 + (3 - count) * 110.0;
    _playTone(frequency: freq, durationMs: 140);
  }

  /// Plays feedback for "GO!" test start: distinct high-frequency 880 Hz tone (350 ms)
  static void playGoBeep() {
    try {
      HapticFeedback.heavyImpact();
    } catch (_) {}

    lastEventType = 'go';
    _playTone(frequency: 880.0, durationMs: 350);
  }

  /// Plays feedback for stimulus target taps (e.g., Reaction Test): crisp 600 Hz tone (80 ms)
  static void playTapFeedback() {
    try {
      HapticFeedback.selectionClick();
    } catch (_) {}

    lastEventType = 'tap';
    _playTone(frequency: 600.0, durationMs: 80);
  }

  /// Plays warning feedback for false starts, timeouts, or errors: low 260 Hz buzz (240 ms)
  static void playWarningFeedback() {
    try {
      HapticFeedback.heavyImpact();
    } catch (_) {}

    lastEventType = 'warning';
    _playTone(frequency: 260.0, durationMs: 240);
  }

  /// Plays feedback when test is completed: two-tone celebratory fanfare (523.25 Hz then 659.25 Hz)
  static void playCompletionFeedback() {
    try {
      HapticFeedback.vibrate();
    } catch (_) {}

    lastEventType = 'completion';
    _playTone(frequency: 523.25, durationMs: 160); // C5
    Future.delayed(const Duration(milliseconds: 180), () {
      _playTone(frequency: 659.25, durationMs: 260); // E5
    });
  }

  /// Stops any currently active tone playback
  static void stopTone() {
    try {
      if (!kIsWeb) {
        _channel.invokeMethod('stopTone').catchError((_) {});
      }
    } catch (_) {}
  }

  /// Cross-platform audio tone playback with native platform synthesis and Web Audio API
  static void _playTone({required double frequency, required int durationMs}) {
    lastFrequency = frequency;
    lastDurationMs = durationMs;

    try {
      if (kIsWeb) {
        playWebTone(frequency, durationMs);
      } else {
        _channel.invokeMethod('playTone', {
          'frequency': frequency,
          'durationMs': durationMs,
        }).catchError((_) {
          // Graceful fallback to SystemSound on unsupported native platforms / tests
          SystemSound.play(SystemSoundType.click);
        });
      }
    } catch (e) {
      debugPrint('FeedbackService tone playback notice: $e');
      try {
        SystemSound.play(SystemSoundType.click);
      } catch (_) {}
    }
  }
}
