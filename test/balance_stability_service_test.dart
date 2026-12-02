import 'package:flutter_test/flutter_test.dart';
import 'package:athlete_iq/core/services/balance_geometry_engine.dart';
import 'package:athlete_iq/core/services/balance_stability_service.dart';

void main() {
  group('BalanceStabilityService State Machine & Hysteresis', () {
    late BalanceStabilityService service;

    setUp(() {
      service = BalanceStabilityService();
    });

    BalanceGeometryResult makeResult({
      double torsoInclination = 1.0,
      double pelvicTilt = 1.0,
      double stanceFootX = 0.50,
      double liftedFootClearance = 0.15,
      double stanceFootDisplacement = 0.0,
      double landmarkConfidence = 0.90,
      bool isValid = true,
      String message = 'Valid balance geometry',
    }) {
      return BalanceGeometryResult(
        torsoInclinationDegrees: torsoInclination,
        pelvicTiltDegrees: pelvicTilt,
        stanceFootX: stanceFootX,
        liftedFootClearance: liftedFootClearance,
        stanceFootDisplacement: stanceFootDisplacement,
        landmarkConfidence: landmarkConfidence,
        isValid: isValid,
        message: message,
      );
    }

    // 1. Initializing to stable
    test('1. Initializing to stable: first valid stable frame transitions state to stable', () {
      expect(service.state, BalanceStabilityState.initializing);
      expect(service.committedHoldMs, 0);

      final snap = service.processFrame(
        makeResult(),
        timestampMs: 0,
      );

      expect(snap.currentState, BalanceStabilityState.stable);
      expect(snap.feedbackMessage, equals('Stable posture'));
      expect(snap.committedHoldMs, 0);
      expect(snap.isBalanceLost, isFalse);
      expect(snap.isValidObservation, isTrue);
      expect(snap.isTimerRunning, isTrue);
    });

    // 2. Stable posture remains stable
    test('2. Stable posture remains stable and accumulates committed hold time', () {
      service.processFrame(makeResult(), timestampMs: 0);

      // Subsequent stable frames at 100ms intervals
      service.processFrame(makeResult(torsoInclination: 1.2), timestampMs: 100);
      service.processFrame(makeResult(torsoInclination: 0.8), timestampMs: 200);
      final snap = service.processFrame(makeResult(torsoInclination: 1.0), timestampMs: 500);

      expect(snap.currentState, BalanceStabilityState.stable);
      expect(snap.committedHoldMs, 500);
      expect(snap.committedHoldSeconds, 0.50);
      expect(snap.smoothedSway, closeTo(1.0, 0.5));
      expect(snap.isTimerRunning, isTrue);
    });

    // 3. Small movements do not trigger swaying
    test('3. Small micro-movements (below 5.0° threshold) do not trigger swaying', () {
      service.processFrame(makeResult(), timestampMs: 0);

      // Micro-sway between 2.0° and 3.5° (under 5.0°)
      service.processFrame(makeResult(torsoInclination: 2.5), timestampMs: 100);
      service.processFrame(makeResult(torsoInclination: 3.2), timestampMs: 200);
      service.processFrame(makeResult(torsoInclination: 3.5), timestampMs: 300);
      final snap = service.processFrame(makeResult(torsoInclination: 2.8), timestampMs: 400);

      expect(snap.currentState, BalanceStabilityState.stable);
      expect(snap.feedbackMessage, equals('Stable posture'));
      expect(snap.isBalanceLost, isFalse);
    });

    // 4. Sustained sway triggers swaying
    test('4. Sustained sway (>=200ms) transitions state to swaying', () {
      service.processFrame(makeResult(), timestampMs: 0);

      // Sway begins at t = 1000 (torso inclination 7.0° > 5.0°)
      // At t = 1000: duration = 0ms (< 200ms) -> remains stable
      final snap1 = service.processFrame(makeResult(torsoInclination: 7.0), timestampMs: 1000);
      expect(snap1.currentState, BalanceStabilityState.stable);

      // At t = 1100: duration = 100ms (< 200ms) -> remains stable
      final snap2 = service.processFrame(makeResult(torsoInclination: 7.0), timestampMs: 1100);
      expect(snap2.currentState, BalanceStabilityState.stable);

      // At t = 1200: duration = 200ms (>= 200ms) -> transitions to swaying
      final snap3 = service.processFrame(makeResult(torsoInclination: 7.0), timestampMs: 1200);
      expect(snap3.currentState, BalanceStabilityState.swaying);
      expect(snap3.feedbackMessage, contains('swaying'));
      expect(snap3.isTimerRunning, isTrue); // Timer continues while swaying
      expect(snap3.committedHoldMs, 1200);
    });

    // 5. A single noisy frame does not trigger balance loss
    test('5. A single noisy frame does not trigger confirmed balance loss', () {
      service.processFrame(makeResult(), timestampMs: 0);
      service.processFrame(makeResult(), timestampMs: 1000);

      // Noisy frame at t = 1100: momentary foot touch-down (clearance 0.0)
      final snapGlitch = service.processFrame(
        makeResult(liftedFootClearance: 0.0),
        timestampMs: 1100,
      );
      expect(snapGlitch.currentState, BalanceStabilityState.balanceLostCandidate);
      expect(snapGlitch.isBalanceLost, isFalse);

      // Next frame at t = 1200: foot is clearly elevated (clearance 0.15)
      final snapRecover = service.processFrame(
        makeResult(liftedFootClearance: 0.15),
        timestampMs: 1200,
      );
      expect(snapRecover.currentState, BalanceStabilityState.stable);
      expect(snapRecover.isBalanceLost, isFalse);
    });

    // 6. Repeated touch-down evidence triggers balanceLostCandidate
    test('6. Repeated touch-down evidence triggers and maintains balanceLostCandidate', () {
      service.processFrame(makeResult(), timestampMs: 0);
      service.processFrame(makeResult(), timestampMs: 500);

      // Frame 1 of touch-down (t = 600, duration 0ms)
      final snap1 = service.processFrame(makeResult(liftedFootClearance: 0.01), timestampMs: 600);
      expect(snap1.currentState, BalanceStabilityState.balanceLostCandidate);
      expect(snap1.feedbackMessage, equals('Checking stability…'));
      expect(snap1.isBalanceLost, isFalse);

      // Frame 2 of touch-down (t = 700, duration 100ms < 200ms)
      final snap2 = service.processFrame(makeResult(liftedFootClearance: 0.01), timestampMs: 700);
      expect(snap2.currentState, BalanceStabilityState.balanceLostCandidate);
      expect(snap2.isBalanceLost, isFalse);
    });

    // 7. Sustained loss-of-balance evidence confirms balanceLost
    test('7. Sustained loss-of-balance evidence (>=200ms) confirms balanceLost', () {
      service.processFrame(makeResult(), timestampMs: 0);

      // Touch-down sustained across 200ms
      service.processFrame(makeResult(liftedFootClearance: 0.0), timestampMs: 1000);
      service.processFrame(makeResult(liftedFootClearance: 0.0), timestampMs: 1100);
      final snapLost = service.processFrame(makeResult(liftedFootClearance: 0.0), timestampMs: 1200);

      expect(snapLost.currentState, BalanceStabilityState.balanceLost);
      expect(snapLost.isBalanceLost, isTrue);
      expect(snapLost.feedbackMessage, equals('Loss of balance detected'));
      expect(snapLost.isTimerRunning, isFalse);
      expect(snapLost.committedHoldMs, 1200);

      // Also verify severe torso lean triggers loss of balance when sustained
      final service2 = BalanceStabilityService();
      service2.processFrame(makeResult(), timestampMs: 0);
      service2.processFrame(makeResult(torsoInclination: 20.0), timestampMs: 500);
      final snapLean = service2.processFrame(makeResult(torsoInclination: 20.0), timestampMs: 700);
      expect(snapLean.currentState, BalanceStabilityState.balanceLost);
      expect(snapLean.isBalanceLost, isTrue);
    });

    // 8. Stable observations recover from swaying
    test('8. Stable observations recover from swaying after 2 consecutive stable frames', () {
      service.processFrame(makeResult(), timestampMs: 0);

      // Enter swaying state at t = 300
      service.processFrame(makeResult(torsoInclination: 8.0), timestampMs: 100);
      service.processFrame(makeResult(torsoInclination: 8.0), timestampMs: 300);
      expect(service.state, BalanceStabilityState.swaying);

      // Frame 1 of recovery at t = 400 (consecutive = 1 < 2) -> remains swaying
      final snap1 = service.processFrame(makeResult(torsoInclination: 1.0), timestampMs: 400);
      expect(snap1.currentState, BalanceStabilityState.swaying);

      // Frame 2 of recovery at t = 500 (consecutive = 2 >= 2) -> transitions to stable
      final snap2 = service.processFrame(makeResult(torsoInclination: 1.0), timestampMs: 500);
      expect(snap2.currentState, BalanceStabilityState.stable);
      expect(snap2.feedbackMessage, equals('Stable posture'));
    });

    // 9. Invalid observations do not create false stability
    test('9. Invalid observations do not create false stability or advance hold timer', () {
      service.processFrame(makeResult(), timestampMs: 0);
      service.processFrame(makeResult(), timestampMs: 500);
      expect(service.committedHoldMs, 500);

      // Invalid observation (e.g. low confidence or non-finite coordinate)
      final snapInvalid = service.processFrame(
        makeResult(isValid: false, message: 'Landmark confidence below required threshold'),
        timestampMs: 1000,
      );

      expect(snapInvalid.isValidObservation, isFalse);
      expect(snapInvalid.isTimerRunning, isFalse);
      expect(service.committedHoldMs, 500); // Timer did NOT advance across invalid gap
    });

    // 10. Missing landmarks lead to appropriate notInFrame handling
    test('10. Missing landmarks lead to notInFrame state and paused timer', () {
      service.processFrame(makeResult(), timestampMs: 0);
      service.processFrame(makeResult(), timestampMs: 400);

      final snapMissing = service.processFrame(
        makeResult(
          isValid: false,
          message: 'One or more required balance landmarks are missing from frame',
        ),
        timestampMs: 600,
      );

      expect(snapMissing.currentState, BalanceStabilityState.notInFrame);
      expect(snapMissing.feedbackMessage, contains('not in frame'));
      expect(snapMissing.isTimerRunning, isFalse);
      expect(service.committedHoldMs, 400);
    });

    // 11. Camera interruption handling
    test('11. Camera interruption pauses hold time and requires reinitialization to recover', () {
      service.processFrame(makeResult(), timestampMs: 0);
      service.processFrame(makeResult(), timestampMs: 1000);
      expect(service.committedHoldMs, 1000);

      // App backgrounded / camera interrupted at t = 1200
      final snapInterrupted = service.notifyCameraInterrupted(timestampMs: 1200);
      expect(snapInterrupted.currentState, BalanceStabilityState.cameraInterrupted);
      expect(snapInterrupted.feedbackMessage, contains('interrupted'));
      expect(service.committedHoldMs, 1200);

      // In-flight frames during interruption are safely ignored
      final snapIgnored = service.processFrame(makeResult(), timestampMs: 1500);
      expect(snapIgnored.currentState, BalanceStabilityState.cameraInterrupted);
      expect(service.committedHoldMs, 1200);

      // Reconnect camera
      service.notifyCameraReinitialized();
      expect(service.state, BalanceStabilityState.initializing);

      // Resumed frames at t = 3000 re-anchors timer without counting the interruption gap (1200-3000)
      service.processFrame(makeResult(), timestampMs: 3000);
      expect(service.committedHoldMs, 1200); // Gap NOT added

      service.processFrame(makeResult(), timestampMs: 3200);
      expect(service.committedHoldMs, 1400); // 200ms added
    });

    // 12. Hold timer freezes only after confirmed loss
    test('12. Hold timer freezes strictly after confirmed loss and does not count post-loss time', () {
      service.processFrame(makeResult(), timestampMs: 0);
      service.processFrame(makeResult(), timestampMs: 1000);
      expect(service.committedHoldMs, 1000);

      // Frame t=1100: first touch-down → candidate (_lossOfBalanceStartMs=1100, duration=0ms)
      final snapCand1 = service.processFrame(makeResult(liftedFootClearance: 0.0), timestampMs: 1100);
      expect(snapCand1.currentState, BalanceStabilityState.balanceLostCandidate);
      expect(service.committedHoldMs, 1100); // Timer still advancing during candidate

      // Frame t=1200: duration=100ms, still below 200ms threshold → still candidate
      final snapCand2 = service.processFrame(makeResult(liftedFootClearance: 0.0), timestampMs: 1200);
      expect(snapCand2.currentState, BalanceStabilityState.balanceLostCandidate);
      expect(snapCand2.isBalanceLost, isFalse);
      expect(service.committedHoldMs, 1200);

      // Frame t=1310: duration=210ms ≥ 200ms threshold → confirmed loss
      final snapLost = service.processFrame(makeResult(liftedFootClearance: 0.0), timestampMs: 1310);
      expect(snapLost.currentState, BalanceStabilityState.balanceLost);
      expect(snapLost.isBalanceLost, isTrue);
      expect(snapLost.feedbackMessage, equals('Loss of balance detected'));
      expect(snapLost.isTimerRunning, isFalse);
      expect(service.committedHoldMs, 1310);

      // Post-loss frames at t=1500, 2000, 3000 must NOT advance the timer
      service.processFrame(makeResult(liftedFootClearance: 0.0), timestampMs: 1500);
      service.processFrame(makeResult(liftedFootClearance: 0.0), timestampMs: 2000);
      final finalSnap = service.processFrame(makeResult(liftedFootClearance: 0.0), timestampMs: 3000);

      expect(finalSnap.currentState, BalanceStabilityState.balanceLost);
      expect(finalSnap.committedHoldMs, 1310); // Strictly frozen
      expect(finalSnap.committedHoldSeconds, closeTo(1.31, 0.01));
    });

    // 13. No double-counting of elapsed time
    test('13. Duplicate and backwards timestamps are rejected without double-counting', () {
      service.processFrame(makeResult(), timestampMs: 0);
      service.processFrame(makeResult(), timestampMs: 500);
      expect(service.committedHoldMs, 500);

      // Duplicate timestamp t = 500
      service.processFrame(makeResult(), timestampMs: 500);
      expect(service.committedHoldMs, 500);

      // Backwards timestamp t = 400
      service.processFrame(makeResult(), timestampMs: 400);
      expect(service.committedHoldMs, 500);

      // Monotonic progression continues normally
      service.processFrame(makeResult(), timestampMs: 750);
      expect(service.committedHoldMs, 750);
    });

    // 14. State reset for a new assessment session
    test('14. State reset reinitializes all buffers and accumulators for a new attempt', () {
      service.processFrame(makeResult(), timestampMs: 0);
      service.processFrame(makeResult(liftedFootClearance: 0.0), timestampMs: 500);
      service.processFrame(makeResult(liftedFootClearance: 0.0), timestampMs: 700);
      expect(service.state, BalanceStabilityState.balanceLost);
      expect(service.isBalanceLost, isTrue);
      expect(service.committedHoldMs, 700);

      // Reset
      service.reset();

      expect(service.state, BalanceStabilityState.initializing);
      expect(service.isBalanceLost, isFalse);
      expect(service.committedHoldMs, 0);
      expect(service.smoothedSway, 0.0);

      // Begin new session
      final snap = service.processFrame(makeResult(), timestampMs: 0);
      expect(snap.currentState, BalanceStabilityState.stable);
      expect(snap.committedHoldMs, 0);
    });
  });
}
