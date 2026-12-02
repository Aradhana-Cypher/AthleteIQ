import 'dart:math' as math;
import 'balance_geometry_engine.dart';

// ---------------------------------------------------------------------------
// Batch 3B-2: Balance Stability State Machine & Hysteresis Engine
//
// Pure Dart service with zero Flutter UI or hardware camera dependencies.
// Consumes [BalanceGeometryResult] from [BalanceGeometryEngine] (Batch 3B-1)
// and evaluates:
//   • Exponential moving average (EMA) sway smoothing
//   • Sustained sway detection (approx. 200ms threshold)
//   • Loss of balance detection (touch-down, hop, severe stumble; approx. 200ms confirmation)
//   • Two-frame recovery from swaying to stable
//   • Official committed hold-time tracking with freeze on confirmed loss
//   • Camera interruption & not-in-frame handling without double-counting elapsed time
// ---------------------------------------------------------------------------

/// Discrete stability states for the AI camera-verified single-leg balance session.
enum BalanceStabilityState {
  /// Session started; awaiting first valid, stable frame.
  initializing,

  /// Athlete is holding a verified stable single-leg stance.
  stable,

  /// Sustained body sway or pelvic tilt detected; hold timer accumulates but warning active.
  swaying,

  /// Immediate foot touch-down, hop, or severe lean detected; pending temporal confirmation.
  balanceLostCandidate,

  /// Confirmed loss of balance after sustained evidence; hold timer permanently frozen.
  balanceLost,

  /// Athlete or key landmarks are outside the camera frame; hold timer paused.
  notInFrame,

  /// Camera stream interrupted (e.g. app backgrounded); hold timer paused.
  cameraInterrupted,
}

/// Centralized, configurable threshold parameters for balance stability evaluation.
class BalanceStabilityConfig {
  /// Maximum torso inclination from vertical (degrees) considered stable posture.
  /// Inclinations above this value indicate body sway.
  final double swayTorsoThresholdDegrees;

  /// Maximum pelvic tilt from horizontal (degrees) considered stable posture.
  /// Tilts above this value indicate lateral pelvic drop.
  final double swayPelvicTiltThresholdDegrees;

  /// Maximum normalized vertical clearance for a foot touch-down candidate.
  /// Clearances at or below this value indicate the lifted foot has touched ground.
  final double lossOfBalanceClearanceThreshold;

  /// Minimum horizontal displacement between consecutive frames for a hop/stumble candidate.
  final double lossOfBalanceDisplacementThreshold;

  /// Severe torso lean (degrees) considered immediate loss-of-balance candidate.
  final double severeTorsoLeanDegrees;

  /// Smoothing factor alpha for exponential moving average of sway in [0.0, 1.0].
  /// Higher values weight recent frames more heavily.
  final double swaySmoothingFactor;

  /// Milliseconds of sustained sway required to transition to [BalanceStabilityState.swaying].
  final int sustainedSwayMs;

  /// Milliseconds of sustained loss-of-balance evidence required to confirm [BalanceStabilityState.balanceLost].
  final int sustainedLossOfBalanceMs;

  /// Number of consecutive stable observations required to recover from [BalanceStabilityState.swaying] to [BalanceStabilityState.stable].
  final int recoveryStableFrames;

  const BalanceStabilityConfig({
    this.swayTorsoThresholdDegrees = 5.0,
    this.swayPelvicTiltThresholdDegrees = 8.0,
    this.lossOfBalanceClearanceThreshold = 0.02,
    this.lossOfBalanceDisplacementThreshold = 0.06,
    this.severeTorsoLeanDegrees = 15.0,
    this.swaySmoothingFactor = 0.30,
    this.sustainedSwayMs = 200,
    this.sustainedLossOfBalanceMs = 200,
    this.recoveryStableFrames = 2,
  });
}

/// Structured immutable output produced after every state machine frame evaluation.
class BalanceStabilitySnapshot {
  /// Current session stability state.
  final BalanceStabilityState currentState;

  /// Exponentially smoothed torso sway in degrees.
  final double smoothedSway;

  /// Official committed hold duration in seconds. Non-decreasing.
  double get committedHoldSeconds => committedHoldMs / 1000.0;

  /// Official committed hold duration in integer milliseconds. Non-decreasing.
  final int committedHoldMs;

  /// Contextual human-readable feedback message for UI display.
  final String feedbackMessage;

  /// True when loss of balance has been confirmed.
  final bool isBalanceLost;

  /// Whether the frame represented a valid, usable biomechanical observation.
  final bool isValidObservation;

  /// Whether the hold timer is actively accumulating time.
  final bool isTimerRunning;

  const BalanceStabilitySnapshot({
    required this.currentState,
    required this.smoothedSway,
    required this.committedHoldMs,
    required this.feedbackMessage,
    required this.isBalanceLost,
    required this.isValidObservation,
    required this.isTimerRunning,
  });

  @override
  String toString() =>
      'BalanceStabilitySnapshot(state: $currentState, sway: ${smoothedSway.toStringAsFixed(1)}°, '
      'hold: ${committedHoldSeconds.toStringAsFixed(2)}s, lost: $isBalanceLost, valid: $isValidObservation, msg: "$feedbackMessage")';
}

/// Pure Dart Balance Stability State Machine.
///
/// Filters camera landmark jitter, applies temporal hysteresis to sway and touch-down
/// signals, and manages hold-time accounting.
class BalanceStabilityService {
  final BalanceStabilityConfig config;

  // Session state
  BalanceStabilityState _state = BalanceStabilityState.initializing;
  String _feedbackMessage = 'Preparing balance tracking — stand on one leg in view';
  bool _cameraInterruptionActive = false;

  // Sway smoothing
  double? _smoothedSway;

  // Temporal hysteresis tracking
  int? _swayStartMs;
  int? _lossOfBalanceStartMs;
  int _consecutiveStableFrames = 0;

  // Monotonic timer accounting
  int _committedHoldMs = 0;
  int? _lastAcceptedTimestampMs;
  int? _lastHoldTimestampMs;

  BalanceStabilityService({
    BalanceStabilityConfig? config,
  }) : config = config ?? const BalanceStabilityConfig();

  // ─── Public Getters ──────────────────────────────────────────────────────

  BalanceStabilityState get state => _state;
  int get committedHoldMs => _committedHoldMs;
  double get committedHoldSeconds => _committedHoldMs / 1000.0;
  double get smoothedSway => _smoothedSway ?? 0.0;
  bool get isBalanceLost => _state == BalanceStabilityState.balanceLost;
  bool get isCameraInterrupted => _state == BalanceStabilityState.cameraInterrupted;

  BalanceStabilitySnapshot get currentSnapshot => _snapshot(
        isValidObservation: true,
      );

  // ─── Session Lifecycle ───────────────────────────────────────────────────

  /// Resets all internal state, timer accumulators, and smoothing buffers for a new session.
  void reset() {
    _state = BalanceStabilityState.initializing;
    _feedbackMessage = 'Preparing balance tracking — stand on one leg in view';
    _cameraInterruptionActive = false;
    _smoothedSway = null;
    _swayStartMs = null;
    _lossOfBalanceStartMs = null;
    _consecutiveStableFrames = 0;
    _committedHoldMs = 0;
    _lastAcceptedTimestampMs = null;
    _lastHoldTimestampMs = null;
  }

  /// Notifies the state machine that the camera stream has been interrupted
  /// (e.g. app backgrounded, call received, or camera failure).
  ///
  /// Pauses hold-time accumulation immediately and transitions state to [BalanceStabilityState.cameraInterrupted].
  BalanceStabilitySnapshot notifyCameraInterrupted({int? timestampMs}) {
    if (_lastAcceptedTimestampMs != null &&
        timestampMs != null &&
        timestampMs < _lastAcceptedTimestampMs!) {
      return currentSnapshot;
    }

    if (timestampMs != null && _lastAcceptedTimestampMs != null) {
      _lastAcceptedTimestampMs = math.max(_lastAcceptedTimestampMs!, timestampMs);
    } else if (timestampMs != null) {
      _lastAcceptedTimestampMs = timestampMs;
    }

    // Flush any pending active hold time before pausing
    if (_lastHoldTimestampMs != null &&
        timestampMs != null &&
        _isTimingState(_state) &&
        !isBalanceLost) {
      final delta = math.max(0, timestampMs - _lastHoldTimestampMs!);
      _committedHoldMs += delta;
    }

    _lastHoldTimestampMs = null;
    _cameraInterruptionActive = true;
    _state = BalanceStabilityState.cameraInterrupted;
    _feedbackMessage = 'Camera feed interrupted — hold paused';
    _swayStartMs = null;
    _lossOfBalanceStartMs = null;
    _consecutiveStableFrames = 0;

    return _snapshot(isValidObservation: false);
  }

  /// Notifies the state machine that camera hardware/stream has reinitialized.
  ///
  /// Clears the interruption lock and returns to [BalanceStabilityState.initializing].
  void notifyCameraReinitialized() {
    _cameraInterruptionActive = false;
    _state = BalanceStabilityState.initializing;
    _feedbackMessage = 'Camera reconnected — resume single-leg stance';
    _lastHoldTimestampMs = null;
    _swayStartMs = null;
    _lossOfBalanceStartMs = null;
    _consecutiveStableFrames = 0;
  }

  // ─── Core Frame Processing ───────────────────────────────────────────────

  /// Processes one frame's [BalanceGeometryResult] with a monotonic timestamp in milliseconds.
  ///
  /// Rejects duplicate or backwards timestamps safely.
  BalanceStabilitySnapshot processFrame(
    BalanceGeometryResult result, {
    required int timestampMs,
  }) {
    // 1. Monotonic timestamp guard
    if (_lastAcceptedTimestampMs != null &&
        timestampMs <= _lastAcceptedTimestampMs!) {
      // Duplicate or backwards timestamp — return unchanged snapshot without double-counting
      return _snapshot(isValidObservation: result.isValid);
    }
    _lastAcceptedTimestampMs = timestampMs;

    // 2. Interruption guard
    if (_cameraInterruptionActive) {
      return _snapshot(isValidObservation: false);
    }

    // 3. Invalid observation handling (missing landmarks, collapsed vectors, out of frame)
    if (!result.isValid) {
      _swayStartMs = null;
      _lossOfBalanceStartMs = null;
      _consecutiveStableFrames = 0;
      _lastHoldTimestampMs = null; // Pause timer accumulation during invalid frames

      if (result.message.toLowerCase().contains('missing') ||
          result.message.toLowerCase().contains('outside') ||
          result.message.toLowerCase().contains('not detected')) {
        _state = BalanceStabilityState.notInFrame;
        _feedbackMessage = 'Subject not in frame — step back so full body is visible';
      } else {
        _feedbackMessage = result.message;
        if (_state == BalanceStabilityState.initializing) {
          // Remain initializing
        } else if (_state != BalanceStabilityState.balanceLost) {
          _state = BalanceStabilityState.notInFrame;
        }
      }

      return _snapshot(isValidObservation: false);
    }

    // 4. Update smoothed sway via Exponential Moving Average (EMA)
    final rawSway = result.torsoInclinationDegrees;
    if (_smoothedSway == null) {
      _smoothedSway = rawSway;
    } else {
      _smoothedSway = (config.swaySmoothingFactor * rawSway) +
          ((1.0 - config.swaySmoothingFactor) * _smoothedSway!);
    }

    // 5. If balance was already confirmed lost, stay permanently frozen
    if (_state == BalanceStabilityState.balanceLost) {
      _lastHoldTimestampMs = null;
      return _snapshot(isValidObservation: true);
    }

    // 6. Classify frame-level biomechanical evidence
    final bool hasLossOfBalanceEvidence =
        result.liftedFootClearance <= config.lossOfBalanceClearanceThreshold ||
        result.stanceFootDisplacement >= config.lossOfBalanceDisplacementThreshold ||
        result.torsoInclinationDegrees >= config.severeTorsoLeanDegrees;

    final bool hasSwayEvidence = !hasLossOfBalanceEvidence &&
        (_smoothedSway! >= config.swayTorsoThresholdDegrees ||
         result.pelvicTiltDegrees >= config.swayPelvicTiltThresholdDegrees ||
         result.torsoInclinationDegrees >= config.swayTorsoThresholdDegrees);

    // 7. State transitions & temporal hysteresis

    // ── Scenario A: Loss of Balance Evidence ──
    if (hasLossOfBalanceEvidence) {
      _consecutiveStableFrames = 0;
      _swayStartMs = null;

      _lossOfBalanceStartMs ??= timestampMs;

      final lossDuration = timestampMs - _lossOfBalanceStartMs!;

      if (lossDuration >= config.sustainedLossOfBalanceMs) {
        // Confirmed Loss of Balance!
        _state = BalanceStabilityState.balanceLost;
        _feedbackMessage = 'Loss of balance detected';

        // Add final interval up to confirmation timestamp, then permanently freeze
        if (_lastHoldTimestampMs != null) {
          final delta = math.max(0, timestampMs - _lastHoldTimestampMs!);
          _committedHoldMs += delta;
        }
        _lastHoldTimestampMs = null;
      } else {
        // Pending temporal confirmation (Candidate)
        _state = BalanceStabilityState.balanceLostCandidate;
        _feedbackMessage = 'Checking stability…';

        // Hold timer continues until confirmed loss
        if (_lastHoldTimestampMs != null) {
          final delta = math.max(0, timestampMs - _lastHoldTimestampMs!);
          _committedHoldMs += delta;
        }
        _lastHoldTimestampMs = timestampMs;
      }

      return _snapshot(isValidObservation: true);
    }

    // ── Scenario B: Swaying Evidence ──
    if (hasSwayEvidence) {
      // Safe recovery: clear any transient loss-of-balance candidate
      _lossOfBalanceStartMs = null;
      _consecutiveStableFrames = 0;

      _swayStartMs ??= timestampMs;

      final swayDuration = timestampMs - _swayStartMs!;

      if (swayDuration >= config.sustainedSwayMs) {
        _state = BalanceStabilityState.swaying;
        _feedbackMessage = 'Body swaying — re-center posture';
      } else if (_state == BalanceStabilityState.initializing) {
        _state = BalanceStabilityState.stable;
        _feedbackMessage = 'Stable posture';
      }
      // If already stable, remain stable until sustainedSwayMs threshold is met

      // Hold timer accumulates during active balance (even while swaying)
      if (_lastHoldTimestampMs != null) {
        final delta = math.max(0, timestampMs - _lastHoldTimestampMs!);
        _committedHoldMs += delta;
      }
      _lastHoldTimestampMs = timestampMs;

      return _snapshot(isValidObservation: true);
    }

    // ── Scenario C: Stable Posture ──
    // Clear loss-of-balance candidate sequence immediately upon valid stable evidence
    _lossOfBalanceStartMs = null;
    _swayStartMs = null;

    if (_state == BalanceStabilityState.initializing) {
      _state = BalanceStabilityState.stable;
      _feedbackMessage = 'Stable posture';
      _consecutiveStableFrames = 1;
      _lastHoldTimestampMs = timestampMs;
    } else if (_state == BalanceStabilityState.swaying) {
      _consecutiveStableFrames++;
      if (_consecutiveStableFrames >= config.recoveryStableFrames) {
        _state = BalanceStabilityState.stable;
        _feedbackMessage = 'Stable posture';
      }
      if (_lastHoldTimestampMs != null) {
        final delta = math.max(0, timestampMs - _lastHoldTimestampMs!);
        _committedHoldMs += delta;
      }
      _lastHoldTimestampMs = timestampMs;
    } else {
      // Already stable or recovered from candidate
      _state = BalanceStabilityState.stable;
      _feedbackMessage = 'Stable posture';
      _consecutiveStableFrames++;

      if (_lastHoldTimestampMs != null) {
        final delta = math.max(0, timestampMs - _lastHoldTimestampMs!);
        _committedHoldMs += delta;
      }
      _lastHoldTimestampMs = timestampMs;
    }

    return _snapshot(isValidObservation: true);
  }

  // ─── Helpers ─────────────────────────────────────────────────────────────

  bool _isTimingState(BalanceStabilityState s) {
    return s == BalanceStabilityState.stable ||
        s == BalanceStabilityState.swaying ||
        s == BalanceStabilityState.balanceLostCandidate;
  }

  BalanceStabilitySnapshot _snapshot({
    required bool isValidObservation,
  }) {
    final bool timerRunning = _isTimingState(_state) &&
        !_cameraInterruptionActive &&
        _state != BalanceStabilityState.balanceLost;

    return BalanceStabilitySnapshot(
      currentState: _state,
      smoothedSway: _smoothedSway ?? 0.0,
      committedHoldMs: _committedHoldMs,
      feedbackMessage: _feedbackMessage,
      isBalanceLost: _state == BalanceStabilityState.balanceLost,
      isValidObservation: isValidObservation,
      isTimerRunning: timerRunning,
    );
  }
}
