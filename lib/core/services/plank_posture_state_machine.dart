import 'dart:math' as math;
import 'plank_posture_service.dart';

// ---------------------------------------------------------------------------
// Batch 3A-2: Plank Posture Temporal State Machine & Timer Accounting
//
// Pure Dart. Zero platform dependencies, zero Stopwatch usage.
// Consumes frame-level PlankPostureEvaluation from PlankPostureGeometryEngine
// (Batch 3A-1) and manages:
//   • 3-consecutive-frame fault confirmation with backdated pause
//   • 2-frame recovery confirmation with verified-interval-only commitment
//   • Committed hold-time accounting using integer milliseconds
//   • Immediate pause for uncertainPosture, notInFrame, cameraInterrupted
//
// Timer Accounting Model
// ─────────────────────
//   committedHoldMs  – official, non-decreasing, never contains unverified time
//   _verifiedBaselineMs – timestamp of last verified-good frame (recovery anchor)
//   _firstFaultCandidateMs – timestamp of frame-1 of a pending fault sequence
//
// All timestamps are monotonic integer milliseconds (ms since session start or
// a shared monotonic epoch supplied by the caller). Backwards or duplicate
// timestamps are rejected silently.
// ---------------------------------------------------------------------------

/// Discrete session-level posture states as managed by the temporal state machine.
///
/// Distinct from the instantaneous [PlankPostureState] returned by the geometry
/// engine; the session state reflects confirmed, hysteresis-filtered posture.
enum PlankSessionState {
  /// Awaiting first valid frame after session start or camera reinit.
  initializing,

  /// One or two consecutive faultCandidate frames seen; timer NOT running yet.
  /// UI should display "Checking posture…" rather than confirmed fault messaging.
  checkingPosture,

  /// Athlete has two consecutive verified-good frames; timer accumulating.
  correctPosture,

  /// Confirmed biomechanical fault after 3 consecutive faultCandidate frames.
  /// Timer is paused; fault history has been recorded.
  incorrectPosture,

  /// Borderline confidence or alignment; timer paused immediately.
  uncertainPosture,

  /// Key landmarks missing or geometry invalid; timer paused immediately.
  notInFrame,

  /// Active camera stream was interrupted; timer paused immediately.
  /// Recovery requires explicit camera reinitialization signal before
  /// frame-based recovery can begin.
  cameraInterrupted,
}

/// Snapshot of a single posture fault event recorded in the session fault log.
class PlankFaultRecord {
  /// Session-relative timestamp (ms) of the first faultCandidate frame
  /// that triggered this confirmed fault.
  final int confirmedAtMs;

  /// Fault type that was confirmed after 3 consecutive frames.
  final PlankPostureFault fault;

  /// Duration (ms) of the confirmed fault interval, measured from the first
  /// fault-candidate frame until recovery was confirmed.
  /// Set to 0 until recovery is confirmed.
  int durationMs;

  PlankFaultRecord({
    required this.confirmedAtMs,
    required this.fault,
    this.durationMs = 0,
  });
}

/// Output snapshot produced after every [PlankPostureStateMachine.processFrame] call.
class PlankSessionSnapshot {
  /// Current session state.
  final PlankSessionState sessionState;

  /// Official committed hold time in integer milliseconds.
  /// Non-decreasing across consecutive snapshots.
  final int committedHoldMs;

  /// Convenience getter: committed hold in seconds.
  double get committedHoldSeconds => committedHoldMs / 1000.0;

  /// Human-readable UI feedback message.
  final String feedbackMessage;

  /// Fault history for this session (immutable copy).
  final List<PlankFaultRecord> faultHistory;

  /// Whether the session timer is currently accumulating.
  final bool isTimerRunning;

  const PlankSessionSnapshot({
    required this.sessionState,
    required this.committedHoldMs,
    required this.feedbackMessage,
    required this.faultHistory,
    required this.isTimerRunning,
  });
}

/// Pure Dart temporal state machine for Plank camera posture sessions.
///
/// ### Usage
/// ```dart
/// final sm = PlankPostureStateMachine();
///
/// // On each pose-estimation frame:
/// final snap = sm.processFrame(evaluation, timestampMs: nowMs);
///
/// // On camera stream interruption:
/// final snap = sm.notifyCameraInterrupted(timestampMs: nowMs);
///
/// // On camera reinitialization:
/// sm.notifyCameraReinitialized();
///
/// // At session end:
/// final finalMs = sm.committedHoldMs;
/// ```
class PlankPostureStateMachine {
  // ─── Fault confirmation ──────────────────────────────────────────────────

  /// Number of consecutive faultCandidate frames seen for the current fault type.
  int _consecutiveFaultCount = 0;

  /// Fault type of the current pending fault sequence (may differ if type changes).
  PlankPostureFault _currentFaultType = PlankPostureFault.none;

  /// Session-relative ms timestamp of the FIRST frame in the current fault sequence.
  /// Used for backdated pause accounting.
  int? _firstFaultCandidateMs;

  // ─── Recovery confirmation ───────────────────────────────────────────────

  /// Number of consecutive verified-good frames seen since last non-good frame.
  int _consecutiveGoodCount = 0;

  /// Timestamp of the first verified-good frame in the current recovery sequence.
  /// Timer does NOT commit until the second verified-good frame.
  int? _firstRecoveryGoodMs;

  // ─── Timer accounting ────────────────────────────────────────────────────

  /// Official committed hold time, integer milliseconds. Non-decreasing.
  int _committedHoldMs = 0;

  /// Timestamp of the last accepted frame (for duplicate/backwards detection).
  int? _lastAcceptedTimestampMs;

  // ─── Session state ───────────────────────────────────────────────────────

  PlankSessionState _sessionState = PlankSessionState.initializing;

  /// True when a camera interruption has occurred and has not yet been cleared
  /// by [notifyCameraReinitialized]. Prevents frame-based recovery from starting.
  bool _cameraInterruptionActive = false;

  /// Tracks whether camera interruption ever occurred during this session.
  bool _hasInterruptionOccurred = false;

  // ─── Fault history ───────────────────────────────────────────────────────

  final List<PlankFaultRecord> _faultHistory = [];

  /// Reference to the open fault record (not yet closed by recovery).
  PlankFaultRecord? _openFault;

  // ─── Public getters ──────────────────────────────────────────────────────

  /// Official committed hold time in integer milliseconds. Non-decreasing.
  int get committedHoldMs => _committedHoldMs;

  /// Current session state.
  PlankSessionState get sessionState => _sessionState;

  /// Immutable snapshot of all confirmed fault records this session.
  List<PlankFaultRecord> get faultHistory => List.unmodifiable(_faultHistory);

  /// Timestamp (ms) of the most recently accepted monotonic frame.
  int? get lastAcceptedTimestampMs => _lastAcceptedTimestampMs;

  /// Whether camera stream was interrupted at any point during this session.
  bool get hasInterruptionOccurred => _hasInterruptionOccurred;

  /// Closes any currently open fault record at session end.
  void closeOpenFault({int? timestampMs}) {
    if (_openFault != null) {
      final int endMs =
          timestampMs ?? _lastAcceptedTimestampMs ?? _openFault!.confirmedAtMs;
      _openFault!.durationMs =
          math.max(0, endMs - _openFault!.confirmedAtMs);
      _openFault = null;
    }
  }

  // ─── Core frame processing ───────────────────────────────────────────────

  /// Processes one frame-level [PlankPostureEvaluation] from the geometry engine.
  ///
  /// [timestampMs] must be a monotonic integer millisecond timestamp.
  /// Duplicate or backwards timestamps are silently rejected (snapshot is
  /// returned with unchanged accounting).
  PlankSessionSnapshot processFrame(
    PlankPostureEvaluation eval, {
    required int timestampMs,
  }) {
    // ── Timestamp guard ────────────────────────────────────────────────────
    if (_lastAcceptedTimestampMs != null &&
        timestampMs <= _lastAcceptedTimestampMs!) {
      // Duplicate or backwards timestamp — return unchanged state without modifying accounting.
      return _snapshot();
    }
    _lastAcceptedTimestampMs = timestampMs;

    // ── Camera interruption guard ─────────────────────────────────────────
    // If a camera interruption is active, only notifyCameraReinitialized()
    // clears it. No frame can cause recovery from this state.
    if (_cameraInterruptionActive) {
      return _snapshot();
    }

    final state = eval.state;

    switch (state) {
      case PlankPostureState.correctPosture:
        return _handleCorrectPosture(timestampMs);

      case PlankPostureState.faultCandidate:
        return _handleFaultCandidate(eval, timestampMs);

      case PlankPostureState.uncertainPosture:
        return _handleImmediatePause(
          PlankSessionState.uncertainPosture,
          timestampMs,
          'Form wavering — timer paused',
        );

      case PlankPostureState.notInFrame:
        return _handleImmediatePause(
          PlankSessionState.notInFrame,
          timestampMs,
          'Athlete not detected — timer paused',
        );

      case PlankPostureState.cameraInterrupted:
        return _handleCameraInterrupted(timestampMs);

      case PlankPostureState.initializing:
        // Treat frames during initialising like notInFrame: do not commit time.
        _resetFaultTracking();
        _resetRecovery();
        _sessionState = PlankSessionState.initializing;
        return _snapshot();

      case PlankPostureState.cameraUnavailable:
        return _handleCameraInterrupted(timestampMs);

      case PlankPostureState.incorrectPosture:
        // Geometry engine never emits this directly (Batch 3A-1 invariant).
        // Treat defensively as a fault candidate with no specific fault.
        return _snapshot();
    }
  }

  // ─── Camera lifecycle signals ────────────────────────────────────────────

  /// Call when the device camera stream is interrupted (app backgrounded,
  /// incoming call, permission revoked, etc.).
  PlankSessionSnapshot notifyCameraInterrupted({required int timestampMs}) {
    if (_lastAcceptedTimestampMs != null &&
        timestampMs <= _lastAcceptedTimestampMs!) {
      return _snapshot();
    }
    _lastAcceptedTimestampMs = timestampMs;
    return _handleCameraInterrupted(timestampMs);
  }

  /// Call when the camera stream has been successfully reinitialized after an
  /// interruption. Clears the interruption flag so frame-based recovery can begin.
  ///
  /// Does NOT automatically resume the timer; two consecutive good frames are
  /// still required before [committedHoldMs] resumes accumulating.
  void notifyCameraReinitialized() {
    _cameraInterruptionActive = false;
    _sessionState = PlankSessionState.initializing;
    _resetFaultTracking();
    _resetRecovery();
    // Verified baseline is intentionally NOT reset here; any prior committed
    // time is preserved. The next two good frames will set a fresh baseline.
  }

  // ─── Private handlers ────────────────────────────────────────────────────

  PlankSessionSnapshot _handleCorrectPosture(int timestampMs) {
    _resetFaultTracking();
    _consecutiveGoodCount++;

    if (_consecutiveGoodCount == 1) {
      // First verified-good frame: establish recovery anchor.
      // Do NOT commit any interval yet (the preceding interval may include
      // unverified time from a transient fault sequence).
      _firstRecoveryGoodMs = timestampMs;
      // Stay in whatever pause state we were in (or checkingPosture).
      // Do not transition to correctPosture yet.
      return _snapshot();
    }

    // Second (or later) consecutive good frame: commit the verified interval.
    if (_consecutiveGoodCount >= 2 && _firstRecoveryGoodMs != null) {
      final intervalMs = timestampMs - _firstRecoveryGoodMs!;
      if (intervalMs > 0) {
        _committedHoldMs += intervalMs;
      }
      // Advance the rolling baseline to now so the next frame can commit
      // the interval [now, nextGoodFrame].
      _firstRecoveryGoodMs = timestampMs;

      // Close any open fault record now that recovery is confirmed.
      if (_openFault != null) {
        _openFault!.durationMs =
            timestampMs - _openFault!.confirmedAtMs;
        _openFault = null;
      }

      _sessionState = PlankSessionState.correctPosture;
    }

    return _snapshot();
  }

  PlankSessionSnapshot _handleFaultCandidate(
    PlankPostureEvaluation eval,
    int timestampMs,
  ) {
    final incomingFaultType = eval.fault;

    // Reject faultCandidate with fault type none
    if (incomingFaultType == PlankPostureFault.none) {
      return _handleImmediatePause(
        PlankSessionState.uncertainPosture,
        timestampMs,
        'Invalid fault candidate with no fault type',
      );
    }

    // If the fault type changes, reset the consecutive sequence.
    if (incomingFaultType != _currentFaultType) {
      _consecutiveFaultCount = 0;
      _currentFaultType = incomingFaultType;
      _firstFaultCandidateMs = null;
    }

    _consecutiveFaultCount++;
    _resetRecovery();

    if (_consecutiveFaultCount == 1) {
      // Record the timestamp of the first fault candidate frame.
      _firstFaultCandidateMs = timestampMs;
      _sessionState = PlankSessionState.checkingPosture;
      return _snapshot(feedbackOverride: 'Checking posture\u2026');
    }

    if (_consecutiveFaultCount == 2) {
      _sessionState = PlankSessionState.checkingPosture;
      return _snapshot(feedbackOverride: 'Checking posture\u2026');
    }

    // Third consecutive fault candidate — confirm incorrectPosture.
    if (_consecutiveFaultCount >= 3) {
      // Backdate the pause: exclude the entire debounce window
      // from Frame 1 of the fault sequence onward.
      // We do NOT commit any time from the last good baseline → _firstFaultCandidateMs
      // because that interval may still contain unverified time.
      // Timer is now paused at the timestamp of fault frame 1.

      // Record fault in history only on the transition (3rd frame).
      if (_consecutiveFaultCount == 3) {
        // Close prior open fault if not yet closed so it is never overwritten
        if (_openFault != null) {
          final int closeTs = _firstFaultCandidateMs ?? timestampMs;
          _openFault!.durationMs =
              math.max(0, closeTs - _openFault!.confirmedAtMs);
          _openFault = null;
        }

        final record = PlankFaultRecord(
          confirmedAtMs: _firstFaultCandidateMs ?? timestampMs,
          fault: incomingFaultType,
        );
        _faultHistory.add(record);
        _openFault = record;
      }

      _sessionState = PlankSessionState.incorrectPosture;
      return _snapshot(
        feedbackOverride: eval.message,
      );
    }

    return _snapshot();
  }

  PlankSessionSnapshot _handleImmediatePause(
    PlankSessionState pauseState,
    int timestampMs,
    String message,
  ) {
    // Immediately pauses: discard any pending fault or recovery tracking.
    _resetFaultTracking();
    _resetRecovery();
    // Do not commit any time; verified baseline is cleared.
    _sessionState = pauseState;
    return _snapshot(feedbackOverride: message);
  }

  PlankSessionSnapshot _handleCameraInterrupted(int timestampMs) {
    _cameraInterruptionActive = true;
    _hasInterruptionOccurred = true;
    _resetFaultTracking();
    _resetRecovery();
    _sessionState = PlankSessionState.cameraInterrupted;
    return _snapshot(
      feedbackOverride: 'Camera interrupted — timer paused',
    );
  }

  // ─── Helpers ─────────────────────────────────────────────────────────────

  void _resetFaultTracking() {
    _consecutiveFaultCount = 0;
    _currentFaultType = PlankPostureFault.none;
    _firstFaultCandidateMs = null;
  }

  void _resetRecovery() {
    _consecutiveGoodCount = 0;
    _firstRecoveryGoodMs = null;
  }

  PlankSessionSnapshot _snapshot({String? feedbackOverride}) {
    final message = feedbackOverride ?? _defaultFeedback();
    return PlankSessionSnapshot(
      sessionState: _sessionState,
      committedHoldMs: _committedHoldMs,
      feedbackMessage: message,
      faultHistory: List.unmodifiable(_faultHistory),
      isTimerRunning: _sessionState == PlankSessionState.correctPosture,
    );
  }

  String _defaultFeedback() {
    switch (_sessionState) {
      case PlankSessionState.correctPosture:
        return 'Perfect form — hold steady!';
      case PlankSessionState.checkingPosture:
        return 'Checking posture\u2026';
      case PlankSessionState.incorrectPosture:
        return 'Form fault confirmed — correct your posture';
      case PlankSessionState.uncertainPosture:
        return 'Form wavering — timer paused';
      case PlankSessionState.notInFrame:
        return 'Athlete not detected — timer paused';
      case PlankSessionState.cameraInterrupted:
        return 'Camera interrupted — timer paused';
      case PlankSessionState.initializing:
        return 'Initializing camera\u2026';
    }
  }
}
