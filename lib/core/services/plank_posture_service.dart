import 'dart:math' as math;

/// Discrete states for AI camera-assisted plank posture tracking.
enum PlankPostureState {
  /// Camera feed active, waiting for full body landmarks to appear and settle.
  initializing,

  /// Athlete is in verified good form within strict alignment tolerances.
  correctPosture,

  /// Alignment or confidence is borderline; official timer is paused immediately.
  uncertainPosture,

  /// Instantaneous frame-level fault candidate identified by the geometry engine.
  /// Requires 3 consecutive candidate frames to confirm [incorrectPosture] in state machine.
  faultCandidate,

  /// Confirmed biomechanical fault (confirmed after 3 consecutive fault candidates).
  /// Exclusively assigned by the temporal state machine in Batch 3A-2.
  incorrectPosture,

  /// Key landmarks are occluded, outside the frame, or body is not horizontal.
  notInFrame,

  /// Device camera hardware is missing, disabled, or permission was denied.
  cameraUnavailable,

  /// Active stream was disrupted (app backgrounded, incoming call, or crash).
  cameraInterrupted,
}

/// Specific biomechanical faults identified during a forearm plank hold.
enum PlankPostureFault {
  /// No fault detected; posture is verified or unassessed.
  none,

  /// Pelvis has dropped below the shoulder-to-ankle baseline toward the floor.
  hipsSagging,

  /// Pelvis is elevated above the shoulder-to-ankle baseline toward the ceiling.
  hipsPiking,

  /// Body axis is not aligned horizontally (e.g. standing, crouching, collapsed).
  bodyMisaligned,

  /// Athlete is not sufficiently in frame or landmarks are missing/unreliable.
  athleteNotInFrame,
}

/// Normalized 2D body landmark coordinate in upright display space [0.0, 1.0].
class NormalizedLandmark {
  final double x;
  final double y;
  final double confidence;

  const NormalizedLandmark({
    required this.x,
    required this.y,
    required this.confidence,
  });

  /// Validates that the landmark has finite coordinates strictly within [0.0, 1.0].
  ///
  /// Rejects coordinates containing NaN or Infinity and coordinates outside
  /// the normalized frame boundaries. Never clamps coordinates.
  bool get isValid {
    if (x.isNaN || y.isNaN || x.isInfinite || y.isInfinite) return false;
    if (confidence.isNaN || confidence.isInfinite) return false;
    if (x < 0.0 || x > 1.0 || y < 0.0 || y > 1.0) return false;
    if (confidence < 0.0 || confidence > 1.0) return false;
    return true;
  }

  @override
  String toString() =>
      'NormalizedLandmark(x: ${x.toStringAsFixed(3)}, y: ${y.toStringAsFixed(3)}, conf: ${confidence.toStringAsFixed(2)})';
}

/// Triad of key side-profile body landmarks required for plank posture analysis.
class PlankPoseLandmarks {
  final NormalizedLandmark shoulder;
  final NormalizedLandmark hip;
  final NormalizedLandmark ankle;

  const PlankPoseLandmarks({
    required this.shoulder,
    required this.hip,
    required this.ankle,
  });

  /// True when all three landmarks are present, finite, and strictly within frame.
  bool get isValid =>
      shoulder.isValid && hip.isValid && ankle.isValid;
}

/// Comprehensive posture assessment output for a single evaluated frame.
class PlankPostureEvaluation {
  final PlankPostureState state;
  final PlankPostureFault fault;

  /// Signed deviation from straight line (180°):
  ///   • 0.0° = perfectly straight line
  ///   • Positive (+) = hips sagging toward floor
  ///   • Negative (-) = hips piking toward ceiling
  final double signedDeviationDegrees;

  /// Interior angle at the hip between shoulder-hip and ankle-hip in [0.0, 180.0].
  final double interiorAngleDegrees;

  /// Minimum confidence among the 3 key landmarks.
  final double minConfidence;

  /// Mean confidence across the 3 key landmarks.
  final double meanConfidence;

  /// Informative description of the evaluation for UI and diagnostics.
  final String message;

  /// True if the athlete's head/shoulder is to the left of the ankles (facing left).
  final bool isLeftFacing;

  /// Ratio of horizontal span to vertical separation (|x_a - x_s| / |y_a - y_s|).
  final double baselineRatio;

  const PlankPostureEvaluation({
    required this.state,
    required this.fault,
    required this.signedDeviationDegrees,
    required this.interiorAngleDegrees,
    required this.minConfidence,
    required this.meanConfidence,
    required this.message,
    required this.isLeftFacing,
    required this.baselineRatio,
  });

  /// Helper factory for frames that fail spatial or confidence preconditions.
  factory PlankPostureEvaluation.unusable({
    required PlankPostureState state,
    required PlankPostureFault fault,
    required String message,
    double signedDeviation = 0.0,
    double interiorAngle = 180.0,
    double minConfidence = 0.0,
    double meanConfidence = 0.0,
    bool isLeftFacing = true,
    double baselineRatio = 0.0,
  }) {
    return PlankPostureEvaluation(
      state: state,
      fault: fault,
      signedDeviationDegrees: signedDeviation,
      interiorAngleDegrees: interiorAngle,
      minConfidence: minConfidence,
      meanConfidence: meanConfidence,
      message: message,
      isLeftFacing: isLeftFacing,
      baselineRatio: baselineRatio,
    );
  }
}

/// Pure geometric normalization boundary for raw camera coordinates.
///
/// Ensures coordinate transformation (sensor orientation rotation and front-camera
/// horizontal mirroring) occurs exactly once at the ingestion boundary.
/// Strictly rejects invalid or out-of-bounds coordinates without clamping.
class CameraNormalizationTransform {
  /// Transforms raw coordinates (in pixels or raw buffer ratio) into normalized
  /// upright portrait display coordinates [0.0, 1.0].
  ///
  /// Returns `null` if the resulting coordinate is invalid, non-finite, or outside [0.0, 1.0].
  /// Never clamps coordinates into valid ranges.
  static NormalizedLandmark? normalize({
    required double rawX,
    required double rawY,
    required double rawWidth,
    required double rawHeight,
    required double confidence,
    int sensorOrientationDegrees = 0,
    bool isFrontCamera = false,
  }) {
    if (rawWidth <= 0 || rawHeight <= 0) return null;
    if (rawX.isNaN || rawY.isNaN || rawX.isInfinite || rawY.isInfinite) return null;
    if (confidence.isNaN || confidence.isInfinite || confidence < 0.0) return null;

    // 1. Initial ratio in raw sensor buffer space
    double normX = rawX / rawWidth;
    double normY = rawY / rawHeight;

    // 2. Rotate to portrait upright display space
    double rotX;
    double rotY;
    switch (sensorOrientationDegrees) {
      case 90:
        rotX = 1.0 - normY;
        rotY = normX;
        break;
      case 180:
        rotX = 1.0 - normX;
        rotY = 1.0 - normY;
        break;
      case 270:
        rotX = normY;
        rotY = 1.0 - normX;
        break;
      case 0:
      default:
        rotX = normX;
        rotY = normY;
        break;
    }

    // 3. Mirror horizontal axis for front-facing camera
    if (isFrontCamera) {
      rotX = 1.0 - rotX;
    }

    // 4. Strict rejection check — never clamp
    final landmark = NormalizedLandmark(
      x: rotX,
      y: rotY,
      confidence: confidence.clamp(0.0, 1.0),
    );

    if (!landmark.isValid) {
      return null;
    }

    return landmark;
  }
}

/// Pure Dart geometry engine for Forearm Plank posture evaluation.
///
/// Contains zero platform-specific dependencies, camera controllers, or timers.
/// Executes deterministic signed geometry, spatial vector invariants, confidence
/// gating, and non-overlapping threshold classification.
class PlankPostureGeometryEngine {
  // Biomechanical Threshold Constants
  static const double minHorizontalSeparation = 0.20; // At least 20% horizontal span
  static const double minSegmentLength = 0.08;        // At least 8% vector magnitude
  static const double minHorizontalAspectRatio = 1.25;// Body must be horizontal
  static const double confidenceThresholdValid = 0.60;// Minimum confidence for correct form
  static const double confidenceThresholdMin = 0.45;  // Minimum confidence before notInFrame

  // Signed Deviation Boundaries (degrees)
  static const double sagVerifiedBound = 12.0;       // Up to +12.0° sag is correct form
  static const double pikeVerifiedBound = -10.0;     // Down to -10.0° pike is correct form
  static const double sagUncertainBound = 20.0;      // +12.0° < δ ≤ +20.0° is uncertain sag
  static const double pikeUncertainBound = -16.0;    // -16.0° ≤ δ < -10.0° is uncertain pike

  /// Evaluates a set of 3 key body landmarks against standardized plank geometry.
  ///
  /// Applies evaluation priorities strictly:
  ///   Priority 1: Coordinate validity & finite sanity.
  ///   Priority 2: Vector length sanity (no collapsed segments).
  ///   Priority 3: Aspect ratio & body orientation (horizontal plank posture).
  ///   Priority 4: Landmark visibility & confidence gating.
  ///   Priority 5: Confidence ambiguity zone (0.45 <= conf < 0.60).
  ///   Priority 6: Signed deviation calculation & non-overlapping threshold gating.
  static PlankPostureEvaluation evaluate(PlankPoseLandmarks? landmarks) {
    // -------------------------------------------------------------------------
    // Priority 1: Coordinate validity & finite sanity
    // -------------------------------------------------------------------------
    if (landmarks == null || !landmarks.isValid) {
      return PlankPostureEvaluation.unusable(
        state: PlankPostureState.notInFrame,
        fault: PlankPostureFault.athleteNotInFrame,
        message: 'Landmarks missing, non-finite, or outside frame boundaries',
      );
    }

    final S = landmarks.shoulder;
    final H = landmarks.hip;
    final A = landmarks.ankle;

    // -------------------------------------------------------------------------
    // Priority 2: Vector length & baseline separation sanity
    // -------------------------------------------------------------------------
    final double vSHx = H.x - S.x;
    final double vSHy = H.y - S.y;
    final double lenSH = math.sqrt(vSHx * vSHx + vSHy * vSHy);

    final double vHAx = A.x - H.x;
    final double vHAy = A.y - H.y;
    final double lenHA = math.sqrt(vHAx * vHAx + vHAy * vHAy);

    if (lenSH < minSegmentLength || lenHA < minSegmentLength) {
      return PlankPostureEvaluation.unusable(
        state: PlankPostureState.notInFrame,
        fault: PlankPostureFault.athleteNotInFrame,
        message: 'Body segments collapsed or zero-length vector detected',
      );
    }

    final double deltaX = (A.x - S.x).abs();
    if (deltaX < minHorizontalSeparation) {
      return PlankPostureEvaluation.unusable(
        state: PlankPostureState.notInFrame,
        fault: PlankPostureFault.athleteNotInFrame,
        message: 'Insufficient horizontal span between shoulder and ankle',
      );
    }

    // -------------------------------------------------------------------------
    // Priority 3: Aspect ratio & horizontal body orientation
    // -------------------------------------------------------------------------
    final double deltaY = (A.y - S.y).abs();
    final double baselineRatio = deltaX / math.max(deltaY, 0.001);

    if (baselineRatio < minHorizontalAspectRatio) {
      return PlankPostureEvaluation.unusable(
        state: PlankPostureState.notInFrame,
        fault: PlankPostureFault.bodyMisaligned,
        message: 'Body orientation is near-vertical or collapsed (plank must be horizontal)',
        baselineRatio: baselineRatio,
      );
    }

    // -------------------------------------------------------------------------
    // Priority 4: Landmark visibility & confidence gating
    // -------------------------------------------------------------------------
    final double minConf = math.min(S.confidence, math.min(H.confidence, A.confidence));
    final double meanConf = (S.confidence + H.confidence + A.confidence) / 3.0;

    if (minConf < confidenceThresholdMin) {
      return PlankPostureEvaluation.unusable(
        state: PlankPostureState.notInFrame,
        fault: PlankPostureFault.athleteNotInFrame,
        message: 'Key landmarks occluded or confidence below visibility threshold ($minConf < 0.45)',
        minConfidence: minConf,
        meanConfidence: meanConf,
        baselineRatio: baselineRatio,
      );
    }

    // -------------------------------------------------------------------------
    // Determine athlete facing direction
    // -------------------------------------------------------------------------
    final bool isLeftFacing = S.x < A.x;

    // -------------------------------------------------------------------------
    // Signed vertical displacement calculation
    // -------------------------------------------------------------------------
    // Compute expected baseline Y coordinate at horizontal coordinate H.x
    final double t = (H.x - S.x) / (A.x - S.x);
    final double yBaseline = S.y + t * (A.y - S.y);
    final double deltaYHip = H.y - yBaseline;

    // -------------------------------------------------------------------------
    // Interior angle calculation at hip joint
    // -------------------------------------------------------------------------
    // Vector 1: Hip to Shoulder (S - H)
    final double v1x = S.x - H.x;
    final double v1y = S.y - H.y;
    final double mag1 = math.sqrt(v1x * v1x + v1y * v1y);

    // Vector 2: Hip to Ankle (A - H)
    final double v2x = A.x - H.x;
    final double v2y = A.y - H.y;
    final double mag2 = math.sqrt(v2x * v2x + v2y * v2y);

    final double dot = v1x * v2x + v1y * v2y;
    final double cosTheta = (dot / (mag1 * mag2)).clamp(-1.0, 1.0);
    final double theta = math.acos(cosTheta) * (180.0 / math.pi);

    // -------------------------------------------------------------------------
    // Signed deviation calculation (delta)
    // In camera coordinates, positive Y points down toward the floor.
    // deltaYHip > 0 => Hip is below shoulder-ankle line => Sagging (+δ).
    // deltaYHip < 0 => Hip is above shoulder-ankle line => Piking (-δ).
    // -------------------------------------------------------------------------
    final double deviationMagnitude = (180.0 - theta).abs();
    final double signedDeviation = deltaYHip >= 0.0
        ? deviationMagnitude
        : -deviationMagnitude;

    // -------------------------------------------------------------------------
    // Priority 5: Confidence ambiguity zone (0.45 <= minConf < 0.60)
    // -------------------------------------------------------------------------
    if (minConf < confidenceThresholdValid) {
      return PlankPostureEvaluation(
        state: PlankPostureState.uncertainPosture,
        fault: PlankPostureFault.none,
        signedDeviationDegrees: signedDeviation,
        interiorAngleDegrees: theta,
        minConfidence: minConf,
        meanConfidence: meanConf,
        message: 'Borderline landmark confidence (${minConf.toStringAsFixed(2)}); timer paused',
        isLeftFacing: isLeftFacing,
        baselineRatio: baselineRatio,
      );
    }

    // -------------------------------------------------------------------------
    // Priority 6: Non-overlapping threshold classification
    // -------------------------------------------------------------------------
    if (signedDeviation > sagUncertainBound) {
      // Instantaneous Sag Fault Candidate: δ > +20.0°
      return PlankPostureEvaluation(
        state: PlankPostureState.faultCandidate,
        fault: PlankPostureFault.hipsSagging,
        signedDeviationDegrees: signedDeviation,
        interiorAngleDegrees: theta,
        minConfidence: minConf,
        meanConfidence: meanConf,
        message: 'Hips sagging toward floor (deviation: +${signedDeviation.toStringAsFixed(1)}°)',
        isLeftFacing: isLeftFacing,
        baselineRatio: baselineRatio,
      );
    } else if (signedDeviation < pikeUncertainBound) {
      // Instantaneous Pike Fault Candidate: δ < -16.0°
      return PlankPostureEvaluation(
        state: PlankPostureState.faultCandidate,
        fault: PlankPostureFault.hipsPiking,
        signedDeviationDegrees: signedDeviation,
        interiorAngleDegrees: theta,
        minConfidence: minConf,
        meanConfidence: meanConf,
        message: 'Hips piking toward ceiling (deviation: ${signedDeviation.toStringAsFixed(1)}°)',
        isLeftFacing: isLeftFacing,
        baselineRatio: baselineRatio,
      );
    } else if (signedDeviation > sagVerifiedBound) {
      // Uncertain Sag: +12.0° < δ <= +20.0°
      return PlankPostureEvaluation(
        state: PlankPostureState.uncertainPosture,
        fault: PlankPostureFault.none,
        signedDeviationDegrees: signedDeviation,
        interiorAngleDegrees: theta,
        minConfidence: minConf,
        meanConfidence: meanConf,
        message: 'Form wavering: slight hip sag detected (+${signedDeviation.toStringAsFixed(1)}°)',
        isLeftFacing: isLeftFacing,
        baselineRatio: baselineRatio,
      );
    } else if (signedDeviation < pikeVerifiedBound) {
      // Uncertain Pike: -16.0° <= δ < -10.0°
      return PlankPostureEvaluation(
        state: PlankPostureState.uncertainPosture,
        fault: PlankPostureFault.none,
        signedDeviationDegrees: signedDeviation,
        interiorAngleDegrees: theta,
        minConfidence: minConf,
        meanConfidence: meanConf,
        message: 'Form wavering: slight hip elevation detected (${signedDeviation.toStringAsFixed(1)}°)',
        isLeftFacing: isLeftFacing,
        baselineRatio: baselineRatio,
      );
    } else {
      // Verified Correct Form: -10.0° <= δ <= +12.0°
      return PlankPostureEvaluation(
        state: PlankPostureState.correctPosture,
        fault: PlankPostureFault.none,
        signedDeviationDegrees: signedDeviation,
        interiorAngleDegrees: theta,
        minConfidence: minConf,
        meanConfidence: meanConf,
        message: 'Correct straight-line plank posture',
        isLeftFacing: isLeftFacing,
        baselineRatio: baselineRatio,
      );
    }
  }
}
