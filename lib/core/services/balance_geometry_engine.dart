import 'dart:math' as math;
import 'plank_pose_detection_contract.dart';

// ---------------------------------------------------------------------------
// Batch 3B-1: Balance Biomechanics & Geometry Engine
//
// Pure Dart service with zero Flutter UI or camera dependencies.
// Evaluates single-leg stance balance biomechanics from on-device pose landmarks:
//   • Mid-shoulder (11, 12) and mid-hip (23, 24) centers
//   • Torso deviation from vertical (spine inclination in degrees)
//   • Pelvic tilt angle relative to horizontal (hip line in degrees)
//   • Stance vs. lifted foot vertical clearance (ankles 27, 28)
//   • Stance foot horizontal displacement tracking across consecutive frames
//   • Comprehensive landmark confidence and coordinate validity gating
// ---------------------------------------------------------------------------

/// Designated support stance leg for single-leg balance assessment.
enum BalanceStanceLeg {
  left,
  right;

  /// Helper factory to safely parse user selection strings into [BalanceStanceLeg].
  ///
  /// Maps 'left', 'right', 'dominant' (defaulting right), and 'non_dominant' (left).
  static BalanceStanceLeg fromString(
    String? value, {
    BalanceStanceLeg fallback = BalanceStanceLeg.right,
  }) {
    if (value == null) return fallback;
    final normalized = value.trim().toLowerCase();
    if (normalized == 'left') return BalanceStanceLeg.left;
    if (normalized == 'right') return BalanceStanceLeg.right;
    if (normalized == 'dominant') return BalanceStanceLeg.right;
    if (normalized == 'non_dominant' || normalized == 'nondominant') {
      return BalanceStanceLeg.left;
    }
    return fallback;
  }
}

/// Structured immutable output produced by [BalanceGeometryEngine] for a single frame.
class BalanceGeometryResult {
  /// Torso deviation angle from vertical in degrees [0.0, 90.0].
  /// Calculated from the line between mid-shoulder and mid-hip.
  final double torsoInclinationDegrees;

  /// Pelvic tilt angle in degrees [0.0, 90.0] relative to horizontal.
  /// Calculated from the line between left hip (23) and right hip (24).
  final double pelvicTiltDegrees;

  /// Normalized horizontal coordinate [0.0, 1.0] of the stance ankle.
  final double stanceFootX;

  /// Normalized vertical clearance between stance ankle and lifted ankle:
  /// (y_stanceAnkle - y_liftedAnkle).
  ///
  /// Positive when lifted foot is elevated above ground.
  /// Zero or negative when lifted foot touches down or drops below stance level.
  final double liftedFootClearance;

  /// Absolute horizontal displacement of the stance ankle compared to the previous
  /// valid frame: |stanceFootX_current - stanceFootX_previous|.
  /// Returns 0.0 on the first valid frame or when no previous valid frame exists.
  final double stanceFootDisplacement;

  /// Mean in-frame likelihood/confidence across all 6 evaluated landmarks.
  final double landmarkConfidence;

  /// Whether the frame passed all geometric, sanity, and confidence validations.
  final bool isValid;

  /// Diagnostic message or validation failure description.
  final String message;

  const BalanceGeometryResult({
    required this.torsoInclinationDegrees,
    required this.pelvicTiltDegrees,
    required this.stanceFootX,
    required this.liftedFootClearance,
    required this.stanceFootDisplacement,
    required this.landmarkConfidence,
    required this.isValid,
    required this.message,
  });

  /// Factory for frames that fail coordinate, visibility, or confidence preconditions.
  factory BalanceGeometryResult.invalid({
    required String reason,
    double landmarkConfidence = 0.0,
    double stanceFootX = 0.0,
    double stanceFootDisplacement = 0.0,
  }) {
    return BalanceGeometryResult(
      torsoInclinationDegrees: 0.0,
      pelvicTiltDegrees: 0.0,
      stanceFootX: stanceFootX,
      liftedFootClearance: 0.0,
      stanceFootDisplacement: stanceFootDisplacement,
      landmarkConfidence: landmarkConfidence,
      isValid: false,
      message: reason,
    );
  }

  @override
  String toString() =>
      'BalanceGeometryResult(valid: $isValid, torsoInc: ${torsoInclinationDegrees.toStringAsFixed(1)}°, '
      'pelvicTilt: ${pelvicTiltDegrees.toStringAsFixed(1)}°, clearance: ${liftedFootClearance.toStringAsFixed(3)}, '
      'disp: ${stanceFootDisplacement.toStringAsFixed(3)}, conf: ${landmarkConfidence.toStringAsFixed(2)}, msg: $message)';
}

/// Pure Dart biomechanics and geometry engine for Single-Leg Stance Balance.
///
/// Contains zero platform-specific dependencies, camera controllers, or timers.
/// Processes raw pose landmarks and computes robust biomechanical stability metrics.
class BalanceGeometryEngine {
  // Required BlazePose / ML Kit landmark type indices
  static const int leftShoulderIndex = 11;
  static const int rightShoulderIndex = 12;
  static const int leftHipIndex = 23;
  static const int rightHipIndex = 24;
  static const int leftAnkleIndex = 27;
  static const int rightAnkleIndex = 28;

  // Biomechanical Threshold Constants
  static const double defaultMinLandmarkConfidence = 0.50;
  static const double minTorsoVerticalSpan = 0.05; // Torso must have non-collapsed height
  static const double minHipSeparation = 0.02;     // Pelvis must have non-collapsed width

  final double minConfidenceThreshold;
  double? _lastValidStanceFootX;

  BalanceGeometryEngine({
    this.minConfidenceThreshold = defaultMinLandmarkConfidence,
  });

  /// Stance foot X coordinate from the most recent valid frame.
  double? get lastValidStanceFootX => _lastValidStanceFootX;

  /// Resets stateful frame-to-frame displacement tracking.
  void reset() {
    _lastValidStanceFootX = null;
  }

  /// Evaluates a single frame's pose landmarks against single-leg balance biomechanics.
  ///
  /// Parameters:
  /// - [landmarks]: Raw landmarks detected in the frame.
  /// - [stanceLeg]: The designated support foot to test ([BalanceStanceLeg.left] or [BalanceStanceLeg.right]).
  /// - [previousStanceFootX]: Optional override for previous valid stance foot X. If omitted,
  ///   the engine's internal [_lastValidStanceFootX] is used.
  BalanceGeometryResult evaluate({
    required List<RawPoseLandmark> landmarks,
    required BalanceStanceLeg stanceLeg,
    double? previousStanceFootX,
  }) {
    // -------------------------------------------------------------------------
    // Priority 1: Landmark Extraction & Completeness
    // -------------------------------------------------------------------------
    final leftShoulder = _findBestLandmark(landmarks, leftShoulderIndex);
    final rightShoulder = _findBestLandmark(landmarks, rightShoulderIndex);
    final leftHip = _findBestLandmark(landmarks, leftHipIndex);
    final rightHip = _findBestLandmark(landmarks, rightHipIndex);
    final leftAnkle = _findBestLandmark(landmarks, leftAnkleIndex);
    final rightAnkle = _findBestLandmark(landmarks, rightAnkleIndex);

    if (leftShoulder == null ||
        rightShoulder == null ||
        leftHip == null ||
        rightHip == null ||
        leftAnkle == null ||
        rightAnkle == null) {
      return BalanceGeometryResult.invalid(
        reason: 'One or more required balance landmarks are missing from frame',
      );
    }

    final keyLandmarks = [
      leftShoulder,
      rightShoulder,
      leftHip,
      rightHip,
      leftAnkle,
      rightAnkle,
    ];

    // -------------------------------------------------------------------------
    // Priority 2: Coordinate Finite Sanity, Frame Boundaries & Confidence
    // -------------------------------------------------------------------------
    double totalConfidence = 0.0;
    for (final lm in keyLandmarks) {
      if (lm.x.isNaN ||
          lm.x.isInfinite ||
          lm.y.isNaN ||
          lm.y.isInfinite ||
          lm.inFrameLikelihood.isNaN ||
          lm.inFrameLikelihood.isInfinite) {
        return BalanceGeometryResult.invalid(
          reason: 'Non-finite landmark coordinates or confidence detected',
        );
      }

      if (lm.x < 0.0 || lm.x > 1.0 || lm.y < 0.0 || lm.y > 1.0) {
        return BalanceGeometryResult.invalid(
          reason: 'Landmark coordinates fall outside normalized frame boundaries [0.0, 1.0]',
        );
      }

      if (lm.inFrameLikelihood < minConfidenceThreshold) {
        return BalanceGeometryResult.invalid(
          reason: 'Landmark confidence (${lm.inFrameLikelihood.toStringAsFixed(2)}) below required threshold ($minConfidenceThreshold)',
          landmarkConfidence: lm.inFrameLikelihood,
        );
      }

      totalConfidence += lm.inFrameLikelihood;
    }

    final meanConfidence = totalConfidence / keyLandmarks.length;

    // -------------------------------------------------------------------------
    // Priority 3: Mid-Shoulder and Mid-Hip Calculation
    // -------------------------------------------------------------------------
    final midShoulderX = (leftShoulder.x + rightShoulder.x) / 2.0;
    final midShoulderY = (leftShoulder.y + rightShoulder.y) / 2.0;

    final midHipX = (leftHip.x + rightHip.x) / 2.0;
    final midHipY = (leftHip.y + rightHip.y) / 2.0;

    // -------------------------------------------------------------------------
    // Priority 4: Torso Vector Sanity & Vertical Orientation
    // In image coordinates, y increases downwards.
    // Shoulders must be vertically above hips: midShoulderY < midHipY.
    // -------------------------------------------------------------------------
    final torsoVerticalSpan = midHipY - midShoulderY;
    if (torsoVerticalSpan <= 0.0) {
      return BalanceGeometryResult.invalid(
        reason: 'Inverted or horizontal body posture: shoulders are not above hips',
        landmarkConfidence: meanConfidence,
      );
    }

    if (torsoVerticalSpan < minTorsoVerticalSpan) {
      return BalanceGeometryResult.invalid(
        reason: 'Torso vertical vector collapsed below minimum physical threshold',
        landmarkConfidence: meanConfidence,
      );
    }

    // -------------------------------------------------------------------------
    // Priority 5: Torso Inclination (Deviation from Vertical)
    // Vertical reference: dx = 0, dy > 0.
    // Torso angle = atan2(|dx|, dy) * 180 / pi.
    // -------------------------------------------------------------------------
    final torsoDeltaX = (midShoulderX - midHipX).abs();
    final torsoDeltaY = torsoVerticalSpan;
    final torsoInclinationDegrees =
        math.atan2(torsoDeltaX, torsoDeltaY) * (180.0 / math.pi);

    // -------------------------------------------------------------------------
    // Priority 6: Pelvic Tilt Angle
    // Pelvic line connects left hip (23) and right hip (24).
    // Angle relative to horizontal: atan2(|dy|, |dx|) * 180 / pi.
    // -------------------------------------------------------------------------
    final pelvicDeltaX = (rightHip.x - leftHip.x).abs();
    final pelvicDeltaY = (rightHip.y - leftHip.y).abs();

    if (pelvicDeltaX < minHipSeparation) {
      return BalanceGeometryResult.invalid(
        reason: 'Pelvic horizontal span collapsed below minimum threshold',
        landmarkConfidence: meanConfidence,
      );
    }

    final pelvicTiltDegrees =
        math.atan2(pelvicDeltaY, pelvicDeltaX) * (180.0 / math.pi);

    // -------------------------------------------------------------------------
    // Priority 7: Stance vs. Lifted Foot Analysis
    // -------------------------------------------------------------------------
    final RawPoseLandmark stanceAnkle;
    final RawPoseLandmark liftedAnkle;

    switch (stanceLeg) {
      case BalanceStanceLeg.left:
        stanceAnkle = leftAnkle;
        liftedAnkle = rightAnkle;
        break;
      case BalanceStanceLeg.right:
        stanceAnkle = rightAnkle;
        liftedAnkle = leftAnkle;
        break;
    }

    final stanceFootX = stanceAnkle.x;

    // Vertical clearance in normalized space: stance y (ground level) - lifted y (elevated level)
    // Positive = lifted foot is elevated above stance ground baseline.
    // Zero or negative = lifted foot has touched or dropped below stance ground baseline.
    final liftedFootClearance = stanceAnkle.y - liftedAnkle.y;

    // -------------------------------------------------------------------------
    // Priority 8: Stance Foot Horizontal Displacement Tracking
    // -------------------------------------------------------------------------
    final prevX = previousStanceFootX ?? _lastValidStanceFootX;
    final double stanceFootDisplacement =
        prevX != null ? (stanceFootX - prevX).abs() : 0.0;

    // Update internal state anchor
    _lastValidStanceFootX = stanceFootX;

    return BalanceGeometryResult(
      torsoInclinationDegrees: torsoInclinationDegrees,
      pelvicTiltDegrees: pelvicTiltDegrees,
      stanceFootX: stanceFootX,
      liftedFootClearance: liftedFootClearance,
      stanceFootDisplacement: stanceFootDisplacement,
      landmarkConfidence: meanConfidence,
      isValid: true,
      message: 'Valid balance geometry',
    );
  }

  /// Helper extracting the highest-confidence landmark matching [targetIndex].
  static RawPoseLandmark? _findBestLandmark(
    List<RawPoseLandmark> landmarks,
    int targetIndex,
  ) {
    RawPoseLandmark? best;
    for (final lm in landmarks) {
      if (lm.typeIndex == targetIndex) {
        if (best == null || lm.inFrameLikelihood > best.inFrameLikelihood) {
          best = lm;
        }
      }
    }
    return best;
  }
}
