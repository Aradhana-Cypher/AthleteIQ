import 'package:flutter_test/flutter_test.dart';
import 'package:athlete_iq/core/services/feedback_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('FeedbackService Distinct Audio Cues (F1)', () {
    test('Countdown 3, 2, 1 emit ascending distinct frequencies', () {
      // Countdown 3
      FeedbackService.playCountdownBeep(3);
      expect(FeedbackService.lastEventType, 'countdown_3');
      expect(FeedbackService.lastFrequency, 440.0);
      expect(FeedbackService.lastDurationMs, 140);
      final freq3 = FeedbackService.lastFrequency!;

      // Countdown 2
      FeedbackService.playCountdownBeep(2);
      expect(FeedbackService.lastEventType, 'countdown_2');
      expect(FeedbackService.lastFrequency, 550.0);
      expect(FeedbackService.lastDurationMs, 140);
      final freq2 = FeedbackService.lastFrequency!;

      // Countdown 1
      FeedbackService.playCountdownBeep(1);
      expect(FeedbackService.lastEventType, 'countdown_1');
      expect(FeedbackService.lastFrequency, 660.0);
      expect(FeedbackService.lastDurationMs, 140);
      final freq1 = FeedbackService.lastFrequency!;

      // Ascending pitch progression
      expect(freq3, lessThan(freq2));
      expect(freq2, lessThan(freq1));
    });

    test('GO signal emits distinct high-pitch tone with longer duration', () {
      FeedbackService.playGoBeep();
      expect(FeedbackService.lastEventType, 'go');
      expect(FeedbackService.lastFrequency, 880.0);
      expect(FeedbackService.lastDurationMs, 350);

      // GO frequency is higher than all countdown beeps
      expect(FeedbackService.lastFrequency, greaterThan(660.0));
    });

    test('Tap confirmation emits short crisp 600 Hz tone', () {
      FeedbackService.playTapFeedback();
      expect(FeedbackService.lastEventType, 'tap');
      expect(FeedbackService.lastFrequency, 600.0);
      expect(FeedbackService.lastDurationMs, 80);
    });

    test('Timeout warning emits low 260 Hz buzz tone', () {
      FeedbackService.playWarningFeedback();
      expect(FeedbackService.lastEventType, 'warning');
      expect(FeedbackService.lastFrequency, 260.0);
      expect(FeedbackService.lastDurationMs, 240);

      // Warning tone is the lowest frequency among all cues
      expect(FeedbackService.lastFrequency, lessThan(440.0));
    });

    test('Test completion initiates celebratory chime tone', () async {
      FeedbackService.playCompletionFeedback();
      expect(FeedbackService.lastEventType, 'completion');
      expect(FeedbackService.lastFrequency, 523.25); // C5
      expect(FeedbackService.lastDurationMs, 160);

      // Wait for second fanfare tone
      await Future.delayed(const Duration(milliseconds: 220));
      expect(FeedbackService.lastFrequency, 659.25); // E5
      expect(FeedbackService.lastDurationMs, 260);
    });

    test('All 7 required event frequencies are mutually distinguishable', () {
      final recordedFrequencies = <String, double>{};

      FeedbackService.playCountdownBeep(3);
      recordedFrequencies['Countdown 3'] = FeedbackService.lastFrequency!;

      FeedbackService.playCountdownBeep(2);
      recordedFrequencies['Countdown 2'] = FeedbackService.lastFrequency!;

      FeedbackService.playCountdownBeep(1);
      recordedFrequencies['Countdown 1'] = FeedbackService.lastFrequency!;

      FeedbackService.playGoBeep();
      recordedFrequencies['GO'] = FeedbackService.lastFrequency!;

      FeedbackService.playTapFeedback();
      recordedFrequencies['Tap'] = FeedbackService.lastFrequency!;

      FeedbackService.playWarningFeedback();
      recordedFrequencies['Warning'] = FeedbackService.lastFrequency!;

      FeedbackService.playCompletionFeedback();
      recordedFrequencies['Completion'] = FeedbackService.lastFrequency!;

      // Every single event frequency must be unique
      final uniqueFrequencies = recordedFrequencies.values.toSet();
      expect(uniqueFrequencies.length, recordedFrequencies.length,
          reason: 'All event frequencies must be distinctly identifiable');
    });

    test('stopTone executes gracefully without exceptions', () {
      expect(() => FeedbackService.stopTone(), returnsNormally);
    });
  });
}
