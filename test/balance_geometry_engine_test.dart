import 'package:flutter_test/flutter_test.dart';
import 'package:athlete_iq/core/services/balance_geometry_engine.dart';
import 'package:athlete_iq/core/services/plank_pose_detection_contract.dart';

void main() {
  group('BalanceGeometryEngine Biomechanics & Geometry', () {
    late BalanceGeometryEngine engine;

    setUp(() {
      engine = BalanceGeometryEngine();
    });

    List<RawPoseLandmark> createSyntheticPose({
      double leftShoulderX = 0.45,
      double leftShoulderY = 0.25,
      double leftShoulderConf = 0.90,
      double rightShoulderX = 0.55,
      double rightShoulderY = 0.25,
      double rightShoulderConf = 0.90,
      double leftHipX = 0.46,
      double leftHipY = 0.50,
      double leftHipConf = 0.90,
      double rightHipX = 0.54,
      double rightHipY = 0.50,
      double rightHipConf = 0.90,
      double leftAnkleX = 0.48,
      double leftAnkleY = 0.90,
      double leftAnkleConf = 0.90,
      double rightAnkleX = 0.58,
      double rightAnkleY = 0.75, // Lifted foot by default
      double rightAnkleConf = 0.90,
    }) {
      return [
        RawPoseLandmark(
          typeIndex: BalanceGeometryEngine.leftShoulderIndex,
          x: leftShoulderX,
          y: leftShoulderY,
          inFrameLikelihood: leftShoulderConf,
        ),
        RawPoseLandmark(
          typeIndex: BalanceGeometryEngine.rightShoulderIndex,
          x: rightShoulderX,
          y: rightShoulderY,
          inFrameLikelihood: rightShoulderConf,
        ),
        RawPoseLandmark(
          typeIndex: BalanceGeometryEngine.leftHipIndex,
          x: leftHipX,
          y: leftHipY,
          inFrameLikelihood: leftHipConf,
        ),
        RawPoseLandmark(
          typeIndex: BalanceGeometryEngine.rightHipIndex,
          x: rightHipX,
          y: rightHipY,
          inFrameLikelihood: rightHipConf,
        ),
        RawPoseLandmark(
          typeIndex: BalanceGeometryEngine.leftAnkleIndex,
          x: leftAnkleX,
          y: leftAnkleY,
          inFrameLikelihood: leftAnkleConf,
        ),
        RawPoseLandmark(
          typeIndex: BalanceGeometryEngine.rightAnkleIndex,
          x: rightAnkleX,
          y: rightAnkleY,
          inFrameLikelihood: rightAnkleConf,
        ),
      ];
    }

    // 1. Stable upright posture
    test('1. Stable upright posture yields ~0° inclination, level pelvis, and positive clearance', () {
      final pose = createSyntheticPose();
      final result = engine.evaluate(
        landmarks: pose,
        stanceLeg: BalanceStanceLeg.left,
      );

      expect(result.isValid, isTrue);
      expect(result.torsoInclinationDegrees, closeTo(0.0, 0.1));
      expect(result.pelvicTiltDegrees, closeTo(0.0, 0.1));
      expect(result.stanceFootX, closeTo(0.48, 0.001));
      expect(result.liftedFootClearance, closeTo(0.15, 0.001));
      expect(result.stanceFootDisplacement, 0.0);
      expect(result.landmarkConfidence, closeTo(0.90, 0.01));
      expect(result.message, equals('Valid balance geometry'));
    });

    // 2. Moderate torso inclination
    test('2. Moderate torso inclination is accurately calculated', () {
      // Shift mid-shoulder right by 0.03 (from 0.50 to 0.53) with vertical span 0.25
      // atan2(0.03, 0.25) * 180 / pi ~ 6.84°
      final pose = createSyntheticPose(
        leftShoulderX: 0.48,
        rightShoulderX: 0.58,
      );
      final result = engine.evaluate(
        landmarks: pose,
        stanceLeg: BalanceStanceLeg.left,
      );

      expect(result.isValid, isTrue);
      expect(result.torsoInclinationDegrees, closeTo(6.84, 0.1));
      expect(result.pelvicTiltDegrees, closeTo(0.0, 0.1));
    });

    // 3. Severe torso inclination
    test('3. Severe torso inclination is accurately calculated', () {
      // Shift mid-shoulder right by 0.10 (from 0.50 to 0.60) with vertical span 0.25
      // atan2(0.10, 0.25) * 180 / pi ~ 21.80°
      final pose = createSyntheticPose(
        leftShoulderX: 0.55,
        rightShoulderX: 0.65,
      );
      final result = engine.evaluate(
        landmarks: pose,
        stanceLeg: BalanceStanceLeg.left,
      );

      expect(result.isValid, isTrue);
      expect(result.torsoInclinationDegrees, closeTo(21.80, 0.1));
    });

    // 4. Pelvic tilt
    test('4. Pelvic tilt (hip drop) is accurately calculated', () {
      // Left hip y = 0.48, Right hip y = 0.52 (deltaY = 0.04, deltaX = 0.08)
      // atan2(0.04, 0.08) * 180 / pi ~ 26.56°
      final pose = createSyntheticPose(
        leftHipY: 0.48,
        rightHipY: 0.52,
      );
      final result = engine.evaluate(
        landmarks: pose,
        stanceLeg: BalanceStanceLeg.left,
      );

      expect(result.isValid, isTrue);
      expect(result.pelvicTiltDegrees, closeTo(26.56, 0.1));
    });

    // 5. Correct left/right stance-leg selection
    test('5. Correct left vs right stance-leg selection routes stance and lifted ankle properly', () {
      // Pose where Left Ankle is at ground (0.90) and Right Ankle is lifted (0.75)
      final pose = createSyntheticPose(
        leftAnkleX: 0.47,
        leftAnkleY: 0.90,
        rightAnkleX: 0.62,
        rightAnkleY: 0.75,
      );

      // Evaluate with Left as stance leg
      final resultLeft = engine.evaluate(
        landmarks: pose,
        stanceLeg: BalanceStanceLeg.left,
      );
      expect(resultLeft.isValid, isTrue);
      expect(resultLeft.stanceFootX, closeTo(0.47, 0.001));
      expect(resultLeft.liftedFootClearance, closeTo(0.15, 0.001)); // 0.90 - 0.75

      // Evaluate with Right as stance leg on a pose where Right is grounded and Left is lifted
      final poseRightStance = createSyntheticPose(
        leftAnkleX: 0.42,
        leftAnkleY: 0.70, // Left lifted
        rightAnkleX: 0.56,
        rightAnkleY: 0.91, // Right grounded
      );
      final resultRight = engine.evaluate(
        landmarks: poseRightStance,
        stanceLeg: BalanceStanceLeg.right,
      );
      expect(resultRight.isValid, isTrue);
      expect(resultRight.stanceFootX, closeTo(0.56, 0.001));
      expect(resultRight.liftedFootClearance, closeTo(0.21, 0.001)); // 0.91 - 0.70
    });

    // 6. Lifted foot clearance
    test('6. Lifted foot clearance accurately tracks different lift heights', () {
      final poseHighLift = createSyntheticPose(
        leftAnkleY: 0.92,
        rightAnkleY: 0.65,
      );
      final resultHigh = engine.evaluate(
        landmarks: poseHighLift,
        stanceLeg: BalanceStanceLeg.left,
      );
      expect(resultHigh.liftedFootClearance, closeTo(0.27, 0.001));

      final poseLowLift = createSyntheticPose(
        leftAnkleY: 0.90,
        rightAnkleY: 0.86,
      );
      final resultLow = engine.evaluate(
        landmarks: poseLowLift,
        stanceLeg: BalanceStanceLeg.left,
      );
      expect(resultLow.liftedFootClearance, closeTo(0.04, 0.001));
    });

    // 7. Potential foot touch-down
    test('7. Potential foot touch-down produces zero or negative clearance', () {
      // Exactly on ground level
      final poseTouchDown = createSyntheticPose(
        leftAnkleY: 0.90,
        rightAnkleY: 0.90,
      );
      final resultTouch = engine.evaluate(
        landmarks: poseTouchDown,
        stanceLeg: BalanceStanceLeg.left,
      );
      expect(resultTouch.isValid, isTrue);
      expect(resultTouch.liftedFootClearance, closeTo(0.0, 0.001));

      // Stepped below stance level (e.g. foot dropped lower)
      final poseBelowGround = createSyntheticPose(
        leftAnkleY: 0.88,
        rightAnkleY: 0.92,
      );
      final resultBelow = engine.evaluate(
        landmarks: poseBelowGround,
        stanceLeg: BalanceStanceLeg.left,
      );
      expect(resultBelow.isValid, isTrue);
      expect(resultBelow.liftedFootClearance, closeTo(-0.04, 0.001));
    });

    // 8. Sudden stance-foot displacement
    test('8. Sudden stance-foot displacement tracks lateral hops across consecutive frames', () {
      engine.reset();

      // Frame 1: Stance foot at X = 0.48
      final frame1 = createSyntheticPose(leftAnkleX: 0.48);
      final res1 = engine.evaluate(
        landmarks: frame1,
        stanceLeg: BalanceStanceLeg.left,
      );
      expect(res1.stanceFootDisplacement, 0.0);
      expect(engine.lastValidStanceFootX, closeTo(0.48, 0.001));

      // Frame 2: Stance foot hops laterally to X = 0.55 (hop delta = 0.07)
      final frame2 = createSyntheticPose(leftAnkleX: 0.55);
      final res2 = engine.evaluate(
        landmarks: frame2,
        stanceLeg: BalanceStanceLeg.left,
      );
      expect(res2.stanceFootDisplacement, closeTo(0.07, 0.001));
      expect(engine.lastValidStanceFootX, closeTo(0.55, 0.001));

      // Frame 3: Stance foot remains at X = 0.55 (settled)
      final frame3 = createSyntheticPose(leftAnkleX: 0.55);
      final res3 = engine.evaluate(
        landmarks: frame3,
        stanceLeg: BalanceStanceLeg.left,
      );
      expect(res3.stanceFootDisplacement, closeTo(0.0, 0.001));

      // Explicit override parameter test
      final resOverride = engine.evaluate(
        landmarks: frame3,
        stanceLeg: BalanceStanceLeg.left,
        previousStanceFootX: 0.40,
      );
      expect(resOverride.stanceFootDisplacement, closeTo(0.15, 0.001));
    });

    // 9. Missing landmarks
    test('9. Missing required landmarks rejects frame with isValid = false', () {
      final basePose = createSyntheticPose();

      // Missing left shoulder (11)
      final missingShoulder = basePose.where((lm) => lm.typeIndex != 11).toList();
      final res1 = engine.evaluate(
        landmarks: missingShoulder,
        stanceLeg: BalanceStanceLeg.left,
      );
      expect(res1.isValid, isFalse);
      expect(res1.message, contains('missing'));

      // Missing right hip (24)
      final missingHip = basePose.where((lm) => lm.typeIndex != 24).toList();
      final res2 = engine.evaluate(
        landmarks: missingHip,
        stanceLeg: BalanceStanceLeg.left,
      );
      expect(res2.isValid, isFalse);
      expect(res2.message, contains('missing'));

      // Missing stance ankle (27)
      final missingAnkle = basePose.where((lm) => lm.typeIndex != 27).toList();
      final res3 = engine.evaluate(
        landmarks: missingAnkle,
        stanceLeg: BalanceStanceLeg.left,
      );
      expect(res3.isValid, isFalse);
      expect(res3.message, contains('missing'));
    });

    // 10. Low-confidence landmarks
    test('10. Low-confidence landmark (<0.50) rejects frame with isValid = false', () {
      final poseLowConf = createSyntheticPose(
        leftShoulderConf: 0.35, // Below default 0.50 threshold
      );
      final result = engine.evaluate(
        landmarks: poseLowConf,
        stanceLeg: BalanceStanceLeg.left,
      );

      expect(result.isValid, isFalse);
      expect(result.message, contains('below required threshold'));
      expect(result.landmarkConfidence, closeTo(0.35, 0.01));
    });

    // 11. Coordinate boundary and orientation validation
    test('11. Non-finite or out-of-bounds coordinates reject frame', () {
      final poseNan = createSyntheticPose(leftShoulderX: double.nan);
      expect(engine.evaluate(landmarks: poseNan, stanceLeg: BalanceStanceLeg.left).isValid, isFalse);

      final poseInf = createSyntheticPose(rightHipY: double.infinity);
      expect(engine.evaluate(landmarks: poseInf, stanceLeg: BalanceStanceLeg.left).isValid, isFalse);

      final poseOutOfBounds = createSyntheticPose(leftAnkleX: 1.25);
      expect(engine.evaluate(landmarks: poseOutOfBounds, stanceLeg: BalanceStanceLeg.left).isValid, isFalse);
    });

    test('12. Inverted posture (shoulders below hips) rejects frame', () {
      // Inverted: shoulders y = 0.60, hips y = 0.40
      final poseInverted = createSyntheticPose(
        leftShoulderY: 0.60,
        rightShoulderY: 0.60,
        leftHipY: 0.40,
        rightHipY: 0.40,
      );
      final result = engine.evaluate(
        landmarks: poseInverted,
        stanceLeg: BalanceStanceLeg.left,
      );

      expect(result.isValid, isFalse);
      expect(result.message, contains('Inverted or horizontal body posture'));
    });

    test('13. Collapsed torso vector rejects frame', () {
      // Collapsed: shoulders y = 0.49, hips y = 0.50 (span 0.01 < min 0.05)
      final poseCollapsed = createSyntheticPose(
        leftShoulderY: 0.49,
        rightShoulderY: 0.49,
        leftHipY: 0.50,
        rightHipY: 0.50,
      );
      final result = engine.evaluate(
        landmarks: poseCollapsed,
        stanceLeg: BalanceStanceLeg.left,
      );

      expect(result.isValid, isFalse);
      expect(result.message, contains('Torso vertical vector collapsed'));
    });

    test('14. BalanceStanceLeg.fromString parses strings correctly', () {
      expect(BalanceStanceLeg.fromString('left'), BalanceStanceLeg.left);
      expect(BalanceStanceLeg.fromString('LEFT'), BalanceStanceLeg.left);
      expect(BalanceStanceLeg.fromString('right'), BalanceStanceLeg.right);
      expect(BalanceStanceLeg.fromString('RIGHT'), BalanceStanceLeg.right);
      expect(BalanceStanceLeg.fromString('dominant'), BalanceStanceLeg.right);
      expect(BalanceStanceLeg.fromString('non_dominant'), BalanceStanceLeg.left);
      expect(BalanceStanceLeg.fromString('nondominant'), BalanceStanceLeg.left);
      expect(BalanceStanceLeg.fromString(null), BalanceStanceLeg.right);
      expect(BalanceStanceLeg.fromString('unknown', fallback: BalanceStanceLeg.left), BalanceStanceLeg.left);
    });

    test('15. Robust duplicate landmark handling selects highest confidence', () {
      final basePose = createSyntheticPose();
      // Add a duplicate left shoulder (11) with lower confidence
      basePose.add(
        const RawPoseLandmark(
          typeIndex: BalanceGeometryEngine.leftShoulderIndex,
          x: 0.10,
          y: 0.10,
          inFrameLikelihood: 0.20,
        ),
      );

      final result = engine.evaluate(
        landmarks: basePose,
        stanceLeg: BalanceStanceLeg.left,
      );

      // Best landmark with conf 0.90 at (0.45, 0.25) should have been selected
      expect(result.isValid, isTrue);
      expect(result.torsoInclinationDegrees, closeTo(0.0, 0.1));
    });
  });
}
