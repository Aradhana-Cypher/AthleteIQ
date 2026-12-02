import 'package:flutter_test/flutter_test.dart';
import 'package:athlete_iq/core/services/plank_posture_service.dart';
import 'package:athlete_iq/core/services/plank_posture_state_machine.dart';

// ---------------------------------------------------------------------------
// Batch 3A-2: PlankPostureStateMachine Unit Tests
//
// Covers every requirement:
//   • 1, 2, and 3 consecutive fault frames
//   • Different fault types interrupting a sequence
//   • Transient fault candidate followed by good posture
//   • Immediate pause for uncertainPosture and notInFrame
//   • Two-frame recovery confirmation
//   • Recovery reset after an invalid frame
//   • Camera interruption and reinitialization
//   • Timestamp duplicates and backwards timestamps
//   • No negative committed intervals
//   • committedHoldMs monotonicity
//   • Backdated fault pause
//   • Fault history preservation
// ---------------------------------------------------------------------------

// ─── Test helpers ────────────────────────────────────────────────────────────

/// A verified-correct PlankPostureEvaluation (single frame good posture).
PlankPostureEvaluation _goodEval({String message = 'Correct straight-line plank posture'}) {
  return PlankPostureEvaluation(
    state: PlankPostureState.correctPosture,
    fault: PlankPostureFault.none,
    signedDeviationDegrees: 0.0,
    interiorAngleDegrees: 180.0,
    minConfidence: 0.95,
    meanConfidence: 0.95,
    message: message,
    isLeftFacing: true,
    baselineRatio: 2.0,
  );
}

/// A faultCandidate evaluation for sag.
PlankPostureEvaluation _sagFaultCandidate() {
  return PlankPostureEvaluation(
    state: PlankPostureState.faultCandidate,
    fault: PlankPostureFault.hipsSagging,
    signedDeviationDegrees: 25.0,
    interiorAngleDegrees: 155.0,
    minConfidence: 0.90,
    meanConfidence: 0.90,
    message: 'Hips sagging toward floor',
    isLeftFacing: true,
    baselineRatio: 2.0,
  );
}

/// A faultCandidate evaluation for pike.
PlankPostureEvaluation _pikeFaultCandidate() {
  return PlankPostureEvaluation(
    state: PlankPostureState.faultCandidate,
    fault: PlankPostureFault.hipsPiking,
    signedDeviationDegrees: -20.0,
    interiorAngleDegrees: 160.0,
    minConfidence: 0.90,
    meanConfidence: 0.90,
    message: 'Hips piking toward ceiling',
    isLeftFacing: true,
    baselineRatio: 2.0,
  );
}

/// An uncertainPosture evaluation.
PlankPostureEvaluation _uncertainEval() {
  return PlankPostureEvaluation(
    state: PlankPostureState.uncertainPosture,
    fault: PlankPostureFault.none,
    signedDeviationDegrees: 15.0,
    interiorAngleDegrees: 165.0,
    minConfidence: 0.88,
    meanConfidence: 0.88,
    message: 'Form wavering',
    isLeftFacing: true,
    baselineRatio: 2.0,
  );
}

/// A notInFrame evaluation.
PlankPostureEvaluation _notInFrameEval() {
  return PlankPostureEvaluation(
    state: PlankPostureState.notInFrame,
    fault: PlankPostureFault.athleteNotInFrame,
    signedDeviationDegrees: 0.0,
    interiorAngleDegrees: 180.0,
    minConfidence: 0.0,
    meanConfidence: 0.0,
    message: 'Landmarks missing',
    isLeftFacing: true,
    baselineRatio: 0.0,
  );
}

/// A cameraInterrupted evaluation.
PlankPostureEvaluation _cameraInterruptedEval() {
  return PlankPostureEvaluation(
    state: PlankPostureState.cameraInterrupted,
    fault: PlankPostureFault.none,
    signedDeviationDegrees: 0.0,
    interiorAngleDegrees: 180.0,
    minConfidence: 0.0,
    meanConfidence: 0.0,
    message: 'Camera interrupted',
    isLeftFacing: true,
    baselineRatio: 0.0,
  );
}

/// Feed two good frames and return the snapshot after the second.
/// This establishes a timer-running state; first good = t0, second good = t1.
PlankSessionSnapshot _seedTwoGoodFrames(
  PlankPostureStateMachine sm, {
  int t0 = 0,
  int t1 = 100,
}) {
  sm.processFrame(_goodEval(), timestampMs: t0);
  return sm.processFrame(_goodEval(), timestampMs: t1);
}

// ─── Tests ───────────────────────────────────────────────────────────────────

void main() {
  // ─── Fault Confirmation ─────────────────────────────────────────────────

  group('Fault Confirmation', () {
    test('One faultCandidate frame does NOT confirm incorrectPosture', () {
      final sm = PlankPostureStateMachine();
      final snap = sm.processFrame(_sagFaultCandidate(), timestampMs: 0);

      expect(snap.sessionState, isNot(PlankSessionState.incorrectPosture));
      expect(snap.sessionState, PlankSessionState.checkingPosture);
      expect(snap.faultHistory, isEmpty);
    });

    test('Two consecutive faultCandidate frames do NOT confirm incorrectPosture', () {
      final sm = PlankPostureStateMachine();
      sm.processFrame(_sagFaultCandidate(), timestampMs: 0);
      final snap = sm.processFrame(_sagFaultCandidate(), timestampMs: 33);

      expect(snap.sessionState, isNot(PlankSessionState.incorrectPosture));
      expect(snap.sessionState, PlankSessionState.checkingPosture);
      expect(snap.faultHistory, isEmpty);
    });

    test('Three consecutive faultCandidate frames confirm incorrectPosture', () {
      final sm = PlankPostureStateMachine();
      sm.processFrame(_sagFaultCandidate(), timestampMs: 0);
      sm.processFrame(_sagFaultCandidate(), timestampMs: 33);
      final snap = sm.processFrame(_sagFaultCandidate(), timestampMs: 66);

      expect(snap.sessionState, PlankSessionState.incorrectPosture);
      expect(snap.faultHistory.length, 1);
      expect(snap.faultHistory.first.fault, PlankPostureFault.hipsSagging);
    });

    test('Three consecutive faultCandidate frames confirm fault history entry with correct fault type', () {
      final sm = PlankPostureStateMachine();
      sm.processFrame(_pikeFaultCandidate(), timestampMs: 0);
      sm.processFrame(_pikeFaultCandidate(), timestampMs: 33);
      sm.processFrame(_pikeFaultCandidate(), timestampMs: 66);

      expect(sm.faultHistory.length, 1);
      expect(sm.faultHistory.first.fault, PlankPostureFault.hipsPiking);
    });

    test('Different fault type interrupting the sequence resets counter (no confirmation)', () {
      final sm = PlankPostureStateMachine();
      // Two sag frames
      sm.processFrame(_sagFaultCandidate(), timestampMs: 0);
      sm.processFrame(_sagFaultCandidate(), timestampMs: 33);
      // Third frame is a DIFFERENT fault type — sequence resets
      final snap = sm.processFrame(_pikeFaultCandidate(), timestampMs: 66);

      expect(snap.sessionState, isNot(PlankSessionState.incorrectPosture));
      expect(snap.sessionState, PlankSessionState.checkingPosture);
      expect(snap.faultHistory, isEmpty);
    });

    test('Non-fault frame between two fault candidates resets counter', () {
      final sm = PlankPostureStateMachine();
      sm.processFrame(_sagFaultCandidate(), timestampMs: 0);
      sm.processFrame(_goodEval(), timestampMs: 33);  // interrupts sequence
      sm.processFrame(_sagFaultCandidate(), timestampMs: 66);
      final snap = sm.processFrame(_sagFaultCandidate(), timestampMs: 99);

      // Two sag frames after reset — still not confirmed
      expect(snap.sessionState, isNot(PlankSessionState.incorrectPosture));
    });

    test('Fault history is preserved across multiple confirmed faults', () {
      final sm = PlankPostureStateMachine();
      // First fault: sag
      for (int i = 0; i < 3; i++) {
        sm.processFrame(_sagFaultCandidate(), timestampMs: i * 33);
      }
      // Recovery: 2 good frames
      sm.processFrame(_goodEval(), timestampMs: 200);
      sm.processFrame(_goodEval(), timestampMs: 300);

      // Second fault: pike
      for (int i = 0; i < 3; i++) {
        sm.processFrame(_pikeFaultCandidate(), timestampMs: 400 + i * 33);
      }

      expect(sm.faultHistory.length, 2);
      expect(sm.faultHistory[0].fault, PlankPostureFault.hipsSagging);
      expect(sm.faultHistory[1].fault, PlankPostureFault.hipsPiking);
    });

    test('Backdated fault pause: first fault candidate timestamp is recorded', () {
      final sm = PlankPostureStateMachine();
      // Frame 1 of fault at t=100
      sm.processFrame(_sagFaultCandidate(), timestampMs: 100);
      sm.processFrame(_sagFaultCandidate(), timestampMs: 133);
      sm.processFrame(_sagFaultCandidate(), timestampMs: 166);

      // confirmedAtMs must equal the timestamp of Frame 1 (100ms)
      expect(sm.faultHistory.first.confirmedAtMs, 100);
    });
  });

  // ─── Immediate Pause States ──────────────────────────────────────────────

  group('Immediate Pause States', () {
    test('uncertainPosture immediately pauses the timer', () {
      final sm = PlankPostureStateMachine();
      _seedTwoGoodFrames(sm, t0: 0, t1: 100);

      final snap = sm.processFrame(_uncertainEval(), timestampMs: 200);
      expect(snap.sessionState, PlankSessionState.uncertainPosture);
      expect(snap.isTimerRunning, isFalse);
    });

    test('notInFrame immediately pauses the timer', () {
      final sm = PlankPostureStateMachine();
      _seedTwoGoodFrames(sm, t0: 0, t1: 100);

      final snap = sm.processFrame(_notInFrameEval(), timestampMs: 200);
      expect(snap.sessionState, PlankSessionState.notInFrame);
      expect(snap.isTimerRunning, isFalse);
    });

    test('cameraInterrupted immediately pauses the timer', () {
      final sm = PlankPostureStateMachine();
      _seedTwoGoodFrames(sm, t0: 0, t1: 100);

      final snap = sm.processFrame(_cameraInterruptedEval(), timestampMs: 200);
      expect(snap.sessionState, PlankSessionState.cameraInterrupted);
      expect(snap.isTimerRunning, isFalse);
    });

    test('immediatePosture paused frame does not commit unverified time', () {
      final sm = PlankPostureStateMachine();
      _seedTwoGoodFrames(sm, t0: 0, t1: 100);

      final holdBeforePause = sm.committedHoldMs;
      sm.processFrame(_uncertainEval(), timestampMs: 200);
      sm.processFrame(_notInFrameEval(), timestampMs: 300);

      // No additional time should have been committed during pause frames
      expect(sm.committedHoldMs, holdBeforePause);
    });
  });

  // ─── Recovery ────────────────────────────────────────────────────────────

  group('Recovery', () {
    test('First good frame does not resume timer (still paused)', () {
      final sm = PlankPostureStateMachine();
      _seedTwoGoodFrames(sm, t0: 0, t1: 100);

      // Pause
      sm.processFrame(_notInFrameEval(), timestampMs: 200);
      final holdAfterPause = sm.committedHoldMs;

      // First recovery frame — timer must not resume
      final snap = sm.processFrame(_goodEval(), timestampMs: 300);
      expect(snap.sessionState, isNot(PlankSessionState.correctPosture));
      expect(sm.committedHoldMs, holdAfterPause,
          reason: 'No time should be committed on the first recovery frame');
    });

    test('Second consecutive good frame resumes timer and commits verified interval', () {
      final sm = PlankPostureStateMachine();
      _seedTwoGoodFrames(sm, t0: 0, t1: 100);

      sm.processFrame(_notInFrameEval(), timestampMs: 200);
      sm.processFrame(_goodEval(), timestampMs: 300); // 1st recovery
      final snap = sm.processFrame(_goodEval(), timestampMs: 400); // 2nd recovery

      expect(snap.sessionState, PlankSessionState.correctPosture);
      expect(snap.isTimerRunning, isTrue);
      // Committed interval = 400ms - 300ms = 100ms (only the verified span)
      final totalExpected = 100 + 100; // initial seed (t1=100 - t0=0) + recovery (400-300)
      expect(sm.committedHoldMs, totalExpected);
    });

    test('Recovery confirmation requires exactly 2 consecutive good frames', () {
      final sm = PlankPostureStateMachine();
      sm.processFrame(_notInFrameEval(), timestampMs: 0);

      sm.processFrame(_goodEval(), timestampMs: 100); // frame 1
      // Interrupt with a non-good frame
      sm.processFrame(_uncertainEval(), timestampMs: 200);
      // Start again
      sm.processFrame(_goodEval(), timestampMs: 300); // frame 1 again
      final snap = sm.processFrame(_goodEval(), timestampMs: 400); // frame 2

      expect(snap.sessionState, PlankSessionState.correctPosture);
    });

    test('Recovery reset: non-good frame between two good frames resets recovery counter', () {
      final sm = PlankPostureStateMachine();
      sm.processFrame(_notInFrameEval(), timestampMs: 0);

      sm.processFrame(_goodEval(), timestampMs: 100); // 1st good
      sm.processFrame(_notInFrameEval(), timestampMs: 200); // breaks sequence
      sm.processFrame(_goodEval(), timestampMs: 300); // 1st good again (counter reset)
      // After the break, the previous 1st-good is discarded; need 2 more
      expect(sm.sessionState, isNot(PlankSessionState.correctPosture));
    });

    test('Recovery does not commit time from the pause period', () {
      final sm = PlankPostureStateMachine();
      // Establish 100ms committed hold
      _seedTwoGoodFrames(sm, t0: 0, t1: 100);

      // 200ms pause gap
      sm.processFrame(_notInFrameEval(), timestampMs: 300);
      // Recovery at t=500 and t=600
      sm.processFrame(_goodEval(), timestampMs: 500);
      sm.processFrame(_goodEval(), timestampMs: 600);

      // Only verified intervals committed: [0→100] seed + [500→600] recovery = 200ms
      // The [100→500] pause interval must not be counted
      expect(sm.committedHoldMs, 200);
    });

    test('cameraInterrupted state: recovery cannot start until notifyCameraReinitialized is called', () {
      final sm = PlankPostureStateMachine();
      sm.processFrame(_cameraInterruptedEval(), timestampMs: 0);

      // Send good frames while interruption is active — must NOT trigger recovery
      sm.processFrame(_goodEval(), timestampMs: 100);
      sm.processFrame(_goodEval(), timestampMs: 200);

      expect(sm.sessionState, PlankSessionState.cameraInterrupted);
      expect(sm.committedHoldMs, 0);
    });

    test('After notifyCameraReinitialized, two good frames resume timer', () {
      final sm = PlankPostureStateMachine();
      sm.notifyCameraInterrupted(timestampMs: 0);
      sm.notifyCameraReinitialized();

      sm.processFrame(_goodEval(), timestampMs: 100);
      final snap = sm.processFrame(_goodEval(), timestampMs: 200);

      expect(snap.sessionState, PlankSessionState.correctPosture);
      // Committed: [100→200] = 100ms
      expect(sm.committedHoldMs, 100);
    });
  });

  // ─── Timer Accounting ────────────────────────────────────────────────────

  group('Timer Accounting', () {
    test('committedHoldMs starts at 0', () {
      final sm = PlankPostureStateMachine();
      expect(sm.committedHoldMs, 0);
    });

    test('First good frame alone does not commit any time', () {
      final sm = PlankPostureStateMachine();
      sm.processFrame(_goodEval(), timestampMs: 0);
      expect(sm.committedHoldMs, 0);
    });

    test('Two consecutive good frames commit the exact interval between them', () {
      final sm = PlankPostureStateMachine();
      sm.processFrame(_goodEval(), timestampMs: 1000);
      sm.processFrame(_goodEval(), timestampMs: 1100);
      expect(sm.committedHoldMs, 100);
    });

    test('committedHoldMs is non-decreasing (monotonicity)', () {
      final sm = PlankPostureStateMachine();
      final List<int> readings = [];
      int t = 0;

      sm.processFrame(_goodEval(), timestampMs: t);

      // Alternate: good frames, pause, fault sequence, recovery
      t += 100; sm.processFrame(_goodEval(), timestampMs: t);
      readings.add(sm.committedHoldMs);

      t += 100; sm.processFrame(_goodEval(), timestampMs: t);
      readings.add(sm.committedHoldMs);

      t += 50; sm.processFrame(_uncertainEval(), timestampMs: t);
      readings.add(sm.committedHoldMs);

      t += 50; sm.processFrame(_goodEval(), timestampMs: t);
      readings.add(sm.committedHoldMs);

      t += 100; sm.processFrame(_goodEval(), timestampMs: t);
      readings.add(sm.committedHoldMs);

      for (int i = 1; i < readings.length; i++) {
        expect(readings[i], greaterThanOrEqualTo(readings[i - 1]),
            reason: 'committedHoldMs must be non-decreasing at index $i');
      }
    });

    test('No negative committed intervals: negative delta timestamps are rejected', () {
      final sm = PlankPostureStateMachine();
      sm.processFrame(_goodEval(), timestampMs: 100);
      sm.processFrame(_goodEval(), timestampMs: 200);

      final holdBefore = sm.committedHoldMs;
      // Backwards timestamp — must be rejected
      sm.processFrame(_goodEval(), timestampMs: 50);

      expect(sm.committedHoldMs, holdBefore,
          reason: 'Backwards timestamp must not affect committedHoldMs');
      expect(sm.committedHoldMs, greaterThanOrEqualTo(0));
    });

    test('Duplicate timestamp is rejected: committedHoldMs unchanged', () {
      final sm = PlankPostureStateMachine();
      sm.processFrame(_goodEval(), timestampMs: 100);
      sm.processFrame(_goodEval(), timestampMs: 200);
      final hold = sm.committedHoldMs;

      // Exact duplicate
      sm.processFrame(_goodEval(), timestampMs: 200);
      expect(sm.committedHoldMs, hold);
    });

    test('Transient one-frame fault discards no committed time from the good baseline', () {
      // Good baseline at t=100, transient sag at t=200, good at t=300, t=400
      final sm = PlankPostureStateMachine();
      sm.processFrame(_goodEval(), timestampMs: 0);
      sm.processFrame(_goodEval(), timestampMs: 100);  // commits 100ms
      final holdAfterSeed = sm.committedHoldMs; // 100ms

      sm.processFrame(_sagFaultCandidate(), timestampMs: 200); // 1 fault frame → checkingPosture
      sm.processFrame(_goodEval(), timestampMs: 300);  // 1st recovery (no commit yet)
      sm.processFrame(_goodEval(), timestampMs: 400);  // 2nd recovery → commits [300→400] = 100ms

      // Total: 100 (seed) + 100 (recovery interval) = 200ms
      // The [100→300] unverified gap must NOT be counted
      expect(sm.committedHoldMs, holdAfterSeed + 100);
    });

    test('Transient two-frame fault discards the unverified debounce window', () {
      final sm = PlankPostureStateMachine();
      sm.processFrame(_goodEval(), timestampMs: 0);
      sm.processFrame(_goodEval(), timestampMs: 100);  // commits 100ms
      final holdAfterSeed = sm.committedHoldMs;

      sm.processFrame(_sagFaultCandidate(), timestampMs: 200); // fault 1
      sm.processFrame(_sagFaultCandidate(), timestampMs: 233); // fault 2
      sm.processFrame(_goodEval(), timestampMs: 400); // 1st recovery
      sm.processFrame(_goodEval(), timestampMs: 500); // 2nd recovery → commits 100ms

      // [100→400] window discarded; only [400→500] committed from recovery
      expect(sm.committedHoldMs, holdAfterSeed + 100);
    });

    test('Three-frame fault: the debounce window up to frame 1 of fault is excluded', () {
      final sm = PlankPostureStateMachine();
      sm.processFrame(_goodEval(), timestampMs: 0);
      sm.processFrame(_goodEval(), timestampMs: 100);  // commits 100ms
      final holdAfterSeed = sm.committedHoldMs;

      // Fault confirmed at t=166 (3rd consecutive frame starting at t=100's next frame)
      sm.processFrame(_sagFaultCandidate(), timestampMs: 150);
      sm.processFrame(_sagFaultCandidate(), timestampMs: 183);
      sm.processFrame(_sagFaultCandidate(), timestampMs: 216); // confirmed

      // committedHoldMs must not have increased during fault sequence
      expect(sm.committedHoldMs, holdAfterSeed);

      // Recover
      sm.processFrame(_goodEval(), timestampMs: 500);
      sm.processFrame(_goodEval(), timestampMs: 600);

      // Recovery commits [500→600] = 100ms only
      expect(sm.committedHoldMs, holdAfterSeed + 100);
    });

    test('Camera interruption gap is not counted in committed hold time', () {
      final sm = PlankPostureStateMachine();
      sm.processFrame(_goodEval(), timestampMs: 0);
      sm.processFrame(_goodEval(), timestampMs: 100); // 100ms committed

      sm.notifyCameraInterrupted(timestampMs: 200);
      // Large time gap during interruption
      sm.notifyCameraReinitialized();

      sm.processFrame(_goodEval(), timestampMs: 5000);
      sm.processFrame(_goodEval(), timestampMs: 5100); // 100ms committed

      // Only the two verified intervals: [0→100] + [5000→5100]
      expect(sm.committedHoldMs, 200);
    });

    test('committedHoldMs never goes negative under any sequence', () {
      final sm = PlankPostureStateMachine();
      // Throw various edge-case frames
      sm.processFrame(_notInFrameEval(), timestampMs: 0);
      sm.processFrame(_sagFaultCandidate(), timestampMs: 10);
      sm.processFrame(_goodEval(), timestampMs: 20);
      sm.processFrame(_goodEval(), timestampMs: 20); // duplicate
      sm.processFrame(_uncertainEval(), timestampMs: 15); // backwards
      sm.processFrame(_goodEval(), timestampMs: 30);
      sm.processFrame(_goodEval(), timestampMs: 40);

      expect(sm.committedHoldMs, greaterThanOrEqualTo(0));
    });
  });

  // ─── State Transitions ───────────────────────────────────────────────────

  group('State Transitions', () {
    test('Initial state is initializing', () {
      final sm = PlankPostureStateMachine();
      expect(sm.sessionState, PlankSessionState.initializing);
    });

    test('1 good frame → not yet correctPosture (still recovering)', () {
      final sm = PlankPostureStateMachine();
      final snap = sm.processFrame(_goodEval(), timestampMs: 0);
      expect(snap.sessionState, isNot(PlankSessionState.correctPosture));
    });

    test('2 consecutive good frames → correctPosture', () {
      final sm = PlankPostureStateMachine();
      final snap = _seedTwoGoodFrames(sm);
      expect(snap.sessionState, PlankSessionState.correctPosture);
    });

    test('1 fault frame → checkingPosture', () {
      final sm = PlankPostureStateMachine();
      final snap = sm.processFrame(_sagFaultCandidate(), timestampMs: 0);
      expect(snap.sessionState, PlankSessionState.checkingPosture);
    });

    test('2 fault frames → still checkingPosture', () {
      final sm = PlankPostureStateMachine();
      sm.processFrame(_sagFaultCandidate(), timestampMs: 0);
      final snap = sm.processFrame(_sagFaultCandidate(), timestampMs: 33);
      expect(snap.sessionState, PlankSessionState.checkingPosture);
    });

    test('3 fault frames → incorrectPosture', () {
      final sm = PlankPostureStateMachine();
      sm.processFrame(_sagFaultCandidate(), timestampMs: 0);
      sm.processFrame(_sagFaultCandidate(), timestampMs: 33);
      final snap = sm.processFrame(_sagFaultCandidate(), timestampMs: 66);
      expect(snap.sessionState, PlankSessionState.incorrectPosture);
    });

    test('notifyCameraInterrupted transitions to cameraInterrupted', () {
      final sm = PlankPostureStateMachine();
      final snap = sm.notifyCameraInterrupted(timestampMs: 0);
      expect(snap.sessionState, PlankSessionState.cameraInterrupted);
    });

    test('notifyCameraReinitialized resets state to initializing', () {
      final sm = PlankPostureStateMachine();
      sm.notifyCameraInterrupted(timestampMs: 0);
      sm.notifyCameraReinitialized();
      expect(sm.sessionState, PlankSessionState.initializing);
    });
  });

  // ─── UI Feedback Messages ────────────────────────────────────────────────

  group('UI Feedback Messages', () {
    test('checkingPosture shows "Checking posture…" on frames 1 and 2', () {
      final sm = PlankPostureStateMachine();
      final snap1 = sm.processFrame(_sagFaultCandidate(), timestampMs: 0);
      final snap2 = sm.processFrame(_sagFaultCandidate(), timestampMs: 33);

      expect(snap1.feedbackMessage, contains('Checking posture'));
      expect(snap2.feedbackMessage, contains('Checking posture'));
    });

    test('correctPosture shows positive hold message', () {
      final sm = PlankPostureStateMachine();
      final snap = _seedTwoGoodFrames(sm);
      expect(snap.feedbackMessage, isNotEmpty);
      // Should NOT say "Checking posture" when in correct state
      expect(snap.feedbackMessage, isNot(contains('Checking posture')));
    });

    test('isTimerRunning is false in all pause states', () {
      final sm = PlankPostureStateMachine();

      expect(sm.processFrame(_notInFrameEval(), timestampMs: 0).isTimerRunning, isFalse);
      expect(sm.processFrame(_uncertainEval(), timestampMs: 1).isTimerRunning, isFalse);
      expect(sm.processFrame(_sagFaultCandidate(), timestampMs: 2).isTimerRunning, isFalse);
      expect(sm.processFrame(_sagFaultCandidate(), timestampMs: 3).isTimerRunning, isFalse);
      expect(sm.processFrame(_sagFaultCandidate(), timestampMs: 4).isTimerRunning, isFalse); // confirmed fault
    });

    test('isTimerRunning is true only in correctPosture', () {
      final sm = PlankPostureStateMachine();
      final snap = _seedTwoGoodFrames(sm);
      expect(snap.isTimerRunning, isTrue);
    });
  });

  // ─── Fault History ───────────────────────────────────────────────────────

  group('Fault History', () {
    test('faultHistory is empty at session start', () {
      final sm = PlankPostureStateMachine();
      expect(sm.faultHistory, isEmpty);
    });

    test('Only one record added per confirmed fault (not per fault frame)', () {
      final sm = PlankPostureStateMachine();
      // 5 consecutive sag fault frames — only ONE confirmed fault
      for (int i = 0; i < 5; i++) {
        sm.processFrame(_sagFaultCandidate(), timestampMs: i * 33);
      }
      expect(sm.faultHistory.length, 1);
    });

    test('Fault record confirmedAtMs matches first fault candidate timestamp', () {
      final sm = PlankPostureStateMachine();
      sm.processFrame(_sagFaultCandidate(), timestampMs: 500); // first
      sm.processFrame(_sagFaultCandidate(), timestampMs: 533);
      sm.processFrame(_sagFaultCandidate(), timestampMs: 566); // confirmed

      expect(sm.faultHistory.first.confirmedAtMs, 500);
    });

    test('Fault history list from snapshot is immutable', () {
      final sm = PlankPostureStateMachine();
      for (int i = 0; i < 3; i++) {
        sm.processFrame(_sagFaultCandidate(), timestampMs: i * 33);
      }
      final snap = sm.processFrame(_goodEval(), timestampMs: 200);
      // Should not throw
      expect(() => snap.faultHistory.add(PlankFaultRecord(
        confirmedAtMs: 0,
        fault: PlankPostureFault.hipsPiking,
      )), throwsUnsupportedError);
    });
  });
}
