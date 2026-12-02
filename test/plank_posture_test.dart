import 'package:flutter_test/flutter_test.dart';
import 'package:athlete_iq/core/services/plank_posture_service.dart';

void main() {
  group('NormalizedLandmark & Strict Rejection (No Clamping)', () {
    test('Valid coordinates and confidence are accepted', () {
      const landmark = NormalizedLandmark(x: 0.5, y: 0.6, confidence: 0.85);
      expect(landmark.isValid, isTrue);
      expect(landmark.x, 0.5);
      expect(landmark.y, 0.6);
      expect(landmark.confidence, 0.85);
    });

    test('Rejects coordinates containing NaN or Infinity', () {
      expect(const NormalizedLandmark(x: double.nan, y: 0.5, confidence: 0.9).isValid, isFalse);
      expect(const NormalizedLandmark(x: 0.5, y: double.nan, confidence: 0.9).isValid, isFalse);
      expect(const NormalizedLandmark(x: double.infinity, y: 0.5, confidence: 0.9).isValid, isFalse);
      expect(const NormalizedLandmark(x: 0.5, y: double.negativeInfinity, confidence: 0.9).isValid, isFalse);
      expect(const NormalizedLandmark(x: 0.5, y: 0.5, confidence: double.nan).isValid, isFalse);
      expect(const NormalizedLandmark(x: 0.5, y: 0.5, confidence: double.infinity).isValid, isFalse);
    });

    test('Strictly rejects out-of-bounds coordinates (<0.0 or >1.0) without clamping', () {
      expect(const NormalizedLandmark(x: -0.01, y: 0.5, confidence: 0.9).isValid, isFalse);
      expect(const NormalizedLandmark(x: 1.01, y: 0.5, confidence: 0.9).isValid, isFalse);
      expect(const NormalizedLandmark(x: 0.5, y: -0.05, confidence: 0.9).isValid, isFalse);
      expect(const NormalizedLandmark(x: 0.5, y: 1.05, confidence: 0.9).isValid, isFalse);
      expect(const NormalizedLandmark(x: 0.5, y: 0.5, confidence: -0.1).isValid, isFalse);
      expect(const NormalizedLandmark(x: 0.5, y: 0.5, confidence: 1.1).isValid, isFalse);
    });
  });

  group('CameraNormalizationTransform Ingestion Boundary', () {
    test('Normalizes valid raw pixel coordinates into [0.0, 1.0] in portrait orientation', () {
      final normalized = CameraNormalizationTransform.normalize(
        rawX: 360,
        rawY: 640,
        rawWidth: 720,
        rawHeight: 1280,
        confidence: 0.92,
        sensorOrientationDegrees: 0,
        isFrontCamera: false,
      );

      expect(normalized, isNotNull);
      expect(normalized!.x, closeTo(0.5, 0.001));
      expect(normalized.y, closeTo(0.5, 0.001));
      expect(normalized.confidence, closeTo(0.92, 0.001));
      expect(normalized.isValid, isTrue);
    });

    test('Correctly applies 90-degree sensor rotation into upright portrait space', () {
      // Point at raw (1280, 0) in a 1280x720 landscape buffer
      final normalized = CameraNormalizationTransform.normalize(
        rawX: 1280,
        rawY: 0,
        rawWidth: 1280,
        rawHeight: 720,
        confidence: 0.90,
        sensorOrientationDegrees: 90,
        isFrontCamera: false,
      );

      expect(normalized, isNotNull);
      // Under 90 deg: rotX = 1 - normY = 1 - 0 = 1.0; rotY = normX = 1.0
      expect(normalized!.x, closeTo(1.0, 0.001));
      expect(normalized.y, closeTo(1.0, 0.001));
    });

    test('Correctly mirrors front camera along horizontal X axis', () {
      final rear = CameraNormalizationTransform.normalize(
        rawX: 180,
        rawY: 320,
        rawWidth: 720,
        rawHeight: 640,
        confidence: 0.80,
        sensorOrientationDegrees: 0,
        isFrontCamera: false,
      );

      final front = CameraNormalizationTransform.normalize(
        rawX: 180,
        rawY: 320,
        rawWidth: 720,
        rawHeight: 640,
        confidence: 0.80,
        sensorOrientationDegrees: 0,
        isFrontCamera: true,
      );

      expect(rear, isNotNull);
      expect(front, isNotNull);
      expect(rear!.x, closeTo(0.25, 0.001));
      expect(front!.x, closeTo(0.75, 0.001)); // Mirrored: 1.0 - 0.25 = 0.75
      expect(front.y, equals(rear.y));       // Y is unchanged by horizontal mirroring
    });

    test('Rejects invalid or out-of-bounds inputs without clamping', () {
      final invalid = CameraNormalizationTransform.normalize(
        rawX: -50,
        rawY: 300,
        rawWidth: 720,
        rawHeight: 640,
        confidence: 0.80,
      );

      expect(invalid, isNull);

      final nanCoord = CameraNormalizationTransform.normalize(
        rawX: double.nan,
        rawY: 300,
        rawWidth: 720,
        rawHeight: 640,
        confidence: 0.80,
      );

      expect(nanCoord, isNull);
    });
  });

  group('PlankPostureGeometryEngine Safeguards & Precedence', () {
    test('Null or invalid landmarks returns notInFrame', () {
      final evalNull = PlankPostureGeometryEngine.evaluate(null);
      expect(evalNull.state, PlankPostureState.notInFrame);
      expect(evalNull.fault, PlankPostureFault.athleteNotInFrame);

      final evalInvalid = PlankPostureGeometryEngine.evaluate(
        const PlankPoseLandmarks(
          shoulder: NormalizedLandmark(x: 0.2, y: 0.5, confidence: 0.8),
          hip: NormalizedLandmark(x: double.nan, y: 0.5, confidence: 0.8),
          ankle: NormalizedLandmark(x: 0.8, y: 0.5, confidence: 0.8),
        ),
      );
      expect(evalInvalid.state, PlankPostureState.notInFrame);
    });

    test('Rejects zero-length or collapsed body vectors (< 0.08 normalized)', () {
      // Hip is right on top of shoulder (collapsed torso)
      final evalCollapsed = PlankPostureGeometryEngine.evaluate(
        const PlankPoseLandmarks(
          shoulder: NormalizedLandmark(x: 0.50, y: 0.50, confidence: 0.9),
          hip: NormalizedLandmark(x: 0.51, y: 0.50, confidence: 0.9), // dist = 0.01 < 0.08
          ankle: NormalizedLandmark(x: 0.85, y: 0.50, confidence: 0.9),
        ),
      );
      expect(evalCollapsed.state, PlankPostureState.notInFrame);
      expect(evalCollapsed.message, contains('collapsed or zero-length'));
    });

    test('Rejects insufficient horizontal separation (deltaX < 0.20)', () {
      final evalShort = PlankPostureGeometryEngine.evaluate(
        const PlankPoseLandmarks(
          shoulder: NormalizedLandmark(x: 0.42, y: 0.50, confidence: 0.9),
          hip: NormalizedLandmark(x: 0.51, y: 0.50, confidence: 0.9),     // lenSH = 0.09 >= 0.08
          ankle: NormalizedLandmark(x: 0.60, y: 0.50, confidence: 0.9),   // lenHA = 0.09 >= 0.08, deltaX = 0.18 < 0.20
        ),
      );
      expect(evalShort.state, PlankPostureState.notInFrame);
      expect(evalShort.message, contains('Insufficient horizontal span'));
    });

    test('Rejects near-vertical body aspect ratio (< 1.25) as bodyMisaligned', () {
      // Standing upright or vertical collapsed body: deltaX = 0.25, deltaY = 0.60 => ratio = 0.41 < 1.25
      final evalVertical = PlankPostureGeometryEngine.evaluate(
        const PlankPoseLandmarks(
          shoulder: NormalizedLandmark(x: 0.40, y: 0.20, confidence: 0.95),
          hip: NormalizedLandmark(x: 0.50, y: 0.50, confidence: 0.95),
          ankle: NormalizedLandmark(x: 0.65, y: 0.80, confidence: 0.95),
        ),
      );
      expect(evalVertical.state, PlankPostureState.notInFrame);
      expect(evalVertical.fault, PlankPostureFault.bodyMisaligned);
      expect(evalVertical.message, contains('near-vertical'));
    });

    test('Precedence: Vertical body rejects to notInFrame even if confidence is 1.0 and angle is straight', () {
      // Perfectly straight vertical line (standing):
      final eval = PlankPostureGeometryEngine.evaluate(
        const PlankPoseLandmarks(
          shoulder: NormalizedLandmark(x: 0.50, y: 0.10, confidence: 1.0),
          hip: NormalizedLandmark(x: 0.50, y: 0.50, confidence: 1.0),
          ankle: NormalizedLandmark(x: 0.50, y: 0.90, confidence: 1.0),
        ),
      );
      expect(eval.state, PlankPostureState.notInFrame);
      expect(eval.state == PlankPostureState.correctPosture, isFalse);
    });

    test('Precedence: Landmark visibility confidence < 0.45 rejects to notInFrame even if angle is straight', () {
      // Horizontal straight line, but one landmark is occluded / low confidence
      final eval = PlankPostureGeometryEngine.evaluate(
        const PlankPoseLandmarks(
          shoulder: NormalizedLandmark(x: 0.20, y: 0.60, confidence: 0.9),
          hip: NormalizedLandmark(x: 0.50, y: 0.60, confidence: 0.40), // < 0.45
          ankle: NormalizedLandmark(x: 0.80, y: 0.60, confidence: 0.9),
        ),
      );
      expect(eval.state, PlankPostureState.notInFrame);
      expect(eval.fault, PlankPostureFault.athleteNotInFrame);
      expect(eval.message, contains('visibility threshold'));
    });

    test('Precedence: Borderline confidence (0.45 <= conf < 0.60) yields uncertainPosture even if angle is straight', () {
      final eval = PlankPostureGeometryEngine.evaluate(
        const PlankPoseLandmarks(
          shoulder: NormalizedLandmark(x: 0.20, y: 0.60, confidence: 0.9),
          hip: NormalizedLandmark(x: 0.50, y: 0.60, confidence: 0.55), // 0.45 <= conf < 0.60
          ankle: NormalizedLandmark(x: 0.80, y: 0.60, confidence: 0.9),
        ),
      );
      expect(eval.state, PlankPostureState.uncertainPosture);
      expect(eval.fault, PlankPostureFault.none);
      expect(eval.message, contains('Borderline landmark confidence'));
    });
  });

  group('Signed Geometry & Orientation (Sag vs Pike Distinction)', () {
    test('Left-facing athlete: detects straight form, hip sag (+δ), and hip pike (-δ)', () {
      // Left-facing: Shoulder at X=0.20, Ankle at X=0.80
      // 1. Straight form at Y=0.60
      final straight = PlankPostureGeometryEngine.evaluate(
        const PlankPoseLandmarks(
          shoulder: NormalizedLandmark(x: 0.20, y: 0.60, confidence: 0.9),
          hip: NormalizedLandmark(x: 0.50, y: 0.60, confidence: 0.9),
          ankle: NormalizedLandmark(x: 0.80, y: 0.60, confidence: 0.9),
        ),
      );
      expect(straight.isLeftFacing, isTrue);
      expect(straight.interiorAngleDegrees, closeTo(180.0, 0.1));
      expect(straight.signedDeviationDegrees, closeTo(0.0, 0.1));
      expect(straight.state, PlankPostureState.correctPosture);
      expect(straight.fault, PlankPostureFault.none);

      // 2. Hip sag: Pelvis drops toward floor (Y=0.70 > Y_baseline=0.60)
      final sag = PlankPostureGeometryEngine.evaluate(
        const PlankPoseLandmarks(
          shoulder: NormalizedLandmark(x: 0.20, y: 0.60, confidence: 0.9),
          hip: NormalizedLandmark(x: 0.50, y: 0.70, confidence: 0.9), // dropped toward floor
          ankle: NormalizedLandmark(x: 0.80, y: 0.60, confidence: 0.9),
        ),
      );
      expect(sag.isLeftFacing, isTrue);
      expect(sag.signedDeviationDegrees, greaterThan(20.0)); // positive delta
      expect(sag.state, PlankPostureState.faultCandidate);
      expect(sag.fault, PlankPostureFault.hipsSagging);
      expect(sag.message, contains('sagging toward floor'));

      // 3. Hip pike: Pelvis raised toward ceiling (Y=0.50 < Y_baseline=0.60)
      final pike = PlankPostureGeometryEngine.evaluate(
        const PlankPoseLandmarks(
          shoulder: NormalizedLandmark(x: 0.20, y: 0.60, confidence: 0.9),
          hip: NormalizedLandmark(x: 0.50, y: 0.50, confidence: 0.9), // raised toward ceiling
          ankle: NormalizedLandmark(x: 0.80, y: 0.60, confidence: 0.9),
        ),
      );
      expect(pike.isLeftFacing, isTrue);
      expect(pike.signedDeviationDegrees, lessThan(-16.0)); // negative delta
      expect(pike.state, PlankPostureState.faultCandidate);
      expect(pike.fault, PlankPostureFault.hipsPiking);
      expect(pike.message, contains('piking toward ceiling'));
    });

    test('Right-facing athlete: detects straight form, hip sag (+δ), and hip pike (-δ)', () {
      // Right-facing: Shoulder at X=0.80, Ankle at X=0.20
      // 1. Straight form at Y=0.60
      final straight = PlankPostureGeometryEngine.evaluate(
        const PlankPoseLandmarks(
          shoulder: NormalizedLandmark(x: 0.80, y: 0.60, confidence: 0.9),
          hip: NormalizedLandmark(x: 0.50, y: 0.60, confidence: 0.9),
          ankle: NormalizedLandmark(x: 0.20, y: 0.60, confidence: 0.9),
        ),
      );
      expect(straight.isLeftFacing, isFalse);
      expect(straight.interiorAngleDegrees, closeTo(180.0, 0.1));
      expect(straight.signedDeviationDegrees, closeTo(0.0, 0.1));
      expect(straight.state, PlankPostureState.correctPosture);

      // 2. Hip sag: Pelvis drops toward floor (Y=0.70 > Y_baseline=0.60)
      final sag = PlankPostureGeometryEngine.evaluate(
        const PlankPoseLandmarks(
          shoulder: NormalizedLandmark(x: 0.80, y: 0.60, confidence: 0.9),
          hip: NormalizedLandmark(x: 0.50, y: 0.70, confidence: 0.9),
          ankle: NormalizedLandmark(x: 0.20, y: 0.60, confidence: 0.9),
        ),
      );
      expect(sag.isLeftFacing, isFalse);
      expect(sag.signedDeviationDegrees, greaterThan(20.0));
      expect(sag.state, PlankPostureState.faultCandidate);
      expect(sag.fault, PlankPostureFault.hipsSagging);

      // 3. Hip pike: Pelvis raised toward ceiling (Y=0.50 < Y_baseline=0.60)
      final pike = PlankPostureGeometryEngine.evaluate(
        const PlankPoseLandmarks(
          shoulder: NormalizedLandmark(x: 0.80, y: 0.60, confidence: 0.9),
          hip: NormalizedLandmark(x: 0.50, y: 0.50, confidence: 0.9),
          ankle: NormalizedLandmark(x: 0.20, y: 0.60, confidence: 0.9),
        ),
      );
      expect(pike.isLeftFacing, isFalse);
      expect(pike.signedDeviationDegrees, lessThan(-16.0));
      expect(pike.state, PlankPostureState.faultCandidate);
      expect(pike.fault, PlankPostureFault.hipsPiking);
    });

    test('Horizontal mirroring produces identical signed deviation and classification', () {
      // Original left-facing sag:
      final original = PlankPostureGeometryEngine.evaluate(
        const PlankPoseLandmarks(
          shoulder: NormalizedLandmark(x: 0.20, y: 0.60, confidence: 0.88),
          hip: NormalizedLandmark(x: 0.50, y: 0.68, confidence: 0.88),
          ankle: NormalizedLandmark(x: 0.80, y: 0.60, confidence: 0.88),
        ),
      );

      // Horizontally mirrored (x' = 1.0 - x):
      final mirrored = PlankPostureGeometryEngine.evaluate(
        const PlankPoseLandmarks(
          shoulder: NormalizedLandmark(x: 0.80, y: 0.60, confidence: 0.88),
          hip: NormalizedLandmark(x: 0.50, y: 0.68, confidence: 0.88),
          ankle: NormalizedLandmark(x: 0.20, y: 0.60, confidence: 0.88),
        ),
      );

      expect(mirrored.signedDeviationDegrees, closeTo(original.signedDeviationDegrees, 0.001));
      expect(mirrored.interiorAngleDegrees, closeTo(original.interiorAngleDegrees, 0.001));
      expect(mirrored.state, original.state);
      expect(mirrored.fault, original.fault);
    });
  });

  group('Non-Overlapping Threshold Boundaries', () {
    // Helper to synthesize a plank with a specific hip Y coordinate
    PlankPostureEvaluation evaluateAtHipY(double hipY) {
      return PlankPostureGeometryEngine.evaluate(
        PlankPoseLandmarks(
          shoulder: const NormalizedLandmark(x: 0.20, y: 0.60, confidence: 0.9),
          hip: NormalizedLandmark(x: 0.50, y: hipY, confidence: 0.9),
          ankle: const NormalizedLandmark(x: 0.80, y: 0.60, confidence: 0.9),
        ),
      );
    }

    test('Correct Form Boundary: -10.0° <= δ <= +12.0° yields correctPosture', () {
      // δ ≈ +6.0° sag (hipY = 0.616)
      final evalSlightSag = evaluateAtHipY(0.616);
      expect(evalSlightSag.signedDeviationDegrees, greaterThan(0.0));
      expect(evalSlightSag.signedDeviationDegrees, lessThanOrEqualTo(12.0));
      expect(evalSlightSag.state, PlankPostureState.correctPosture);
      expect(evalSlightSag.fault, PlankPostureFault.none);

      // δ ≈ -5.0° pike (hipY = 0.587)
      final evalSlightPike = evaluateAtHipY(0.587);
      expect(evalSlightPike.signedDeviationDegrees, lessThan(0.0));
      expect(evalSlightPike.signedDeviationDegrees, greaterThanOrEqualTo(-10.0));
      expect(evalSlightPike.state, PlankPostureState.correctPosture);
      expect(evalSlightPike.fault, PlankPostureFault.none);
    });

    test('Uncertain Sag Boundary: +12.0° < δ <= +20.0° yields uncertainPosture', () {
      // δ ≈ +16.0° sag (hipY = 0.642)
      final eval = evaluateAtHipY(0.642);
      expect(eval.signedDeviationDegrees, greaterThan(12.0));
      expect(eval.signedDeviationDegrees, lessThanOrEqualTo(20.0));
      expect(eval.state, PlankPostureState.uncertainPosture);
      expect(eval.fault, PlankPostureFault.none);
      expect(eval.message, contains('slight hip sag'));
    });

    test('Uncertain Pike Boundary: -16.0° <= δ < -10.0° yields uncertainPosture', () {
      // δ ≈ -13.0° pike (hipY = 0.565)
      final eval = evaluateAtHipY(0.565);
      expect(eval.signedDeviationDegrees, lessThan(-10.0));
      expect(eval.signedDeviationDegrees, greaterThanOrEqualTo(-16.0));
      expect(eval.state, PlankPostureState.uncertainPosture);
      expect(eval.fault, PlankPostureFault.none);
      expect(eval.message, contains('slight hip elevation'));
    });

    test('Fault Candidate Sag Boundary: δ > +20.0° yields faultCandidate (hipsSagging)', () {
      // δ ≈ +28.0° sag (hipY = 0.675)
      final eval = evaluateAtHipY(0.675);
      expect(eval.signedDeviationDegrees, greaterThan(20.0));
      expect(eval.state, PlankPostureState.faultCandidate);
      expect(eval.fault, PlankPostureFault.hipsSagging);
    });

    test('Fault Candidate Pike Boundary: δ < -16.0° yields faultCandidate (hipsPiking)', () {
      // δ ≈ -25.0° pike (hipY = 0.533)
      final eval = evaluateAtHipY(0.533);
      expect(eval.signedDeviationDegrees, lessThan(-16.0));
      expect(eval.state, PlankPostureState.faultCandidate);
      expect(eval.fault, PlankPostureFault.hipsPiking);
    });

    test('Regression: Single geometry evaluation cannot produce confirmed incorrectPosture', () {
      // Severe sag — geometry engine must return faultCandidate, never incorrectPosture
      final severeSag = evaluateAtHipY(0.85);
      expect(severeSag.state, isNot(PlankPostureState.incorrectPosture),
          reason: 'incorrectPosture is reserved for the temporal state machine after 3 consecutive fault frames');
      expect(severeSag.state, PlankPostureState.faultCandidate);
      expect(severeSag.fault, PlankPostureFault.hipsSagging);

      // Severe pike — same invariant
      final severePike = evaluateAtHipY(0.33);
      expect(severePike.state, isNot(PlankPostureState.incorrectPosture),
          reason: 'incorrectPosture is reserved for the temporal state machine after 3 consecutive fault frames');
      expect(severePike.state, PlankPostureState.faultCandidate);
      expect(severePike.fault, PlankPostureFault.hipsPiking);
    });
  });
}
