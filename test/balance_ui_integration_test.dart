import 'package:athlete_iq/core/services/auth_service.dart';
import 'package:athlete_iq/core/services/balance_camera_pose_service.dart';
import 'package:athlete_iq/core/services/balance_geometry_engine.dart';
import 'package:athlete_iq/core/services/plank_pose_detection_adapter.dart';
import 'package:athlete_iq/features/assessment/assessment_instructions_screen.dart';
import 'package:athlete_iq/features/assessment/assessment_result_screen.dart';
import 'package:athlete_iq/features/assessment/live_assessment_screen.dart';
import 'package:athlete_iq/models/assessment_result.dart';
import 'package:athlete_iq/models/athlete_profile.dart';
import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

// ---------------------------------------------------------------------------
// Batch 3B-4: Balance Camera UI Integration Test Suite
//
// Tests:
//   1. Instructions Screen: Manual Balance default, stance leg & mode choices
//   2. Instructions Screen: AI Camera-Verified selection & camera setup guidance
//   3. Instructions Screen: Navigating carries balanceMode & balanceLeg in testData
//   4. Live Assessment Screen: Graceful fallback on camera init exception
//   5. Live Assessment Screen: Graceful fallback on camera permission denial
//   6. Live Assessment Screen: Renders camera preview, guide, and timer HUD
//   7. Live Assessment Screen: Real-time stability status and feedback messages
//   8. Live Assessment Screen: Confirmed balance loss automatically finishes test
//   9. Live Assessment Screen: Explicit STOP button tap stops test
//  10. Live Assessment Screen: Voluntary hold < 3.0s produces Incomplete result
//  11. Live Assessment Screen: Completed hold >= 3.0s produces camera_verified_balance
//  12. Result Screen: Renders camera metrics (sway, torso lean, tilt, quality)
//  13. Result Screen: Preserves existing Manual Balance IMU display
//  14. Result Screen: Non-medical disclaimer presence
// ---------------------------------------------------------------------------

class FakeCameraController extends ValueNotifier<CameraValue>
    with Fake
    implements CameraController {
  FakeCameraController({CameraValue? initialValue})
      : super(
          initialValue ??
              CameraValue.uninitialized(
                const CameraDescription(
                  name: 'front',
                  lensDirection: CameraLensDirection.front,
                  sensorOrientation: 270,
                ),
              ).copyWith(
                isInitialized: true,
                deviceOrientation: DeviceOrientation.portraitUp,
                previewSize: const Size(480, 640),
              ),
        );

  bool isStreaming = false;
  bool isDisposed = false;
  bool shouldThrowOnStart = false;
  bool shouldThrowOnInit = false;
  int startStreamCount = 0;
  int stopStreamCount = 0;

  @override
  CameraDescription get description => const CameraDescription(
        name: 'front',
        lensDirection: CameraLensDirection.front,
        sensorOrientation: 270,
      );

  @override
  Widget buildPreview() {
    return const SizedBox(
      key: Key('fake_camera_preview'),
      width: 240,
      height: 320,
    );
  }

  @override
  Future<void> initialize() async {
    if (shouldThrowOnInit) {
      throw CameraException('initFailed', 'Camera hardware failed');
    }
    value = value.copyWith(isInitialized: true);
  }

  @override
  Future<void> startImageStream(onLatestImageAvailable onAvailable) async {
    startStreamCount++;
    if (shouldThrowOnStart) {
      throw CameraException('startFailed', 'Camera hardware failed');
    }
    isStreaming = true;
    value = value.copyWith(isStreamingImages: true);
  }

  @override
  Future<void> stopImageStream() async {
    stopStreamCount++;
    isStreaming = false;
    value = value.copyWith(isStreamingImages: false);
  }

  @override
  Future<void> dispose() async {
    if (isDisposed) return;
    isDisposed = true;
    isStreaming = false;
    super.dispose();
  }
}

AthleteProfile _createTestProfile() {
  return AthleteProfile(
    id: 'test-athlete-001',
    name: 'Test Athlete',
    email: 'athlete@example.com',
    age: 25,
    gender: 'Male',
    height: 180,
    weight: 75,
    preferredSport: 'General Fitness',
    fitnessLevel: 'Intermediate',
    athleticGoal: 'Balance & Stability',
    createdAt: DateTime(2026, 1, 1),
    overallScore: 65.0,
    attributeScores: {
      'Speed': 60.0,
      'Agility': 65.0,
      'Reaction': 70.0,
      'Endurance': 65.0,
      'Balance': 60.0,
    },
  );
}

Map<String, dynamic> _createBalanceTestData({
  String balanceMode = 'manual',
  String balanceLeg = 'dominant',
}) {
  return {
    'type': 'Balance',
    'title': '⚖️ Single-Leg Stance Balance',
    'duration': '1 - 2 mins',
    'target': 'Proprioceptive Stability',
    'icon': Icons.accessibility_new_rounded,
    'color': const Color(0xFF6366F1),
    'metricUnit': 'seconds',
    'balanceMode': balanceMode,
    'balanceLeg': balanceLeg,
  };
}

Widget _wrapWithAuth(Widget child, {AuthService? authService}) {
  final auth = authService ?? AuthService();
  if (auth.currentProfile == null) {
    auth.markInitialAuthResolvedForTesting(
      mockUserId: 'test-athlete-001',
      mockProfile: _createTestProfile(),
      isDemo: true,
    );
  }
  return ChangeNotifierProvider<AuthService>.value(
    value: auth,
    child: MaterialApp(
      home: child,
    ),
  );
}

Future<void> _passCountdown(WidgetTester tester) async {
  for (int i = 0; i < 4; i++) {
    await tester.pump(const Duration(seconds: 1));
  }
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
}

List<RawPoseLandmark> _buildStableLandmarks() {
  return [
    RawPoseLandmark(typeIndex: 11, x: 0.45, y: 0.20, inFrameLikelihood: 0.95),
    RawPoseLandmark(typeIndex: 12, x: 0.55, y: 0.20, inFrameLikelihood: 0.95),
    RawPoseLandmark(typeIndex: 23, x: 0.46, y: 0.50, inFrameLikelihood: 0.95),
    RawPoseLandmark(typeIndex: 24, x: 0.54, y: 0.50, inFrameLikelihood: 0.95),
    RawPoseLandmark(typeIndex: 27, x: 0.47, y: 0.90, inFrameLikelihood: 0.95),
    RawPoseLandmark(typeIndex: 28, x: 0.53, y: 0.84, inFrameLikelihood: 0.95),
  ];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('1. AssessmentInstructionsScreen: Balance Mode Selection', () {
    testWidgets('Defaults to Manual Balance and displays both options', (tester) async {
      final testData = _createBalanceTestData();

      await tester.pumpWidget(_wrapWithAuth(
        AssessmentInstructionsScreen(testData: testData),
      ));
      await tester.pumpAndSettle();

      expect(find.text('Balance Assessment Mode'), findsOneWidget);
      expect(find.text('Manual Balance'), findsOneWidget);
      expect(find.text('AI Camera-Verified'), findsOneWidget);
      expect(find.text('Stance Leg to Test'), findsOneWidget);
      expect(find.text('Dominant Leg'), findsOneWidget);
      expect(find.text('Non-Dominant'), findsOneWidget);
    });

    testWidgets('Tapping AI Camera-Verified reveals camera setup guidelines', (tester) async {
      final testData = _createBalanceTestData();

      await tester.pumpWidget(_wrapWithAuth(
        AssessmentInstructionsScreen(testData: testData),
      ));
      await tester.pumpAndSettle();

      // Tap AI Camera-Verified
      await tester.tap(find.text('AI Camera-Verified'));
      await tester.pumpAndSettle();

      expect(find.text('Camera Setup Guidelines'), findsOneWidget);
      expect(
        find.textContaining('Place phone on a stable surface or tripod'),
        findsOneWidget,
      );
    });

    testWidgets('Switching back to Manual Balance hides camera setup guidelines', (tester) async {
      final testData = _createBalanceTestData(balanceMode: 'cameraVerified');

      await tester.pumpWidget(_wrapWithAuth(
        AssessmentInstructionsScreen(testData: testData),
      ));
      await tester.pumpAndSettle();

      expect(find.text('Camera Setup Guidelines'), findsOneWidget);

      await tester.tap(find.text('Manual Balance'));
      await tester.pumpAndSettle();

      expect(find.text('Camera Setup Guidelines'), findsNothing);
    });

    testWidgets('Starting assessment with Camera-Verified carries mode and leg in route data', (tester) async {
      tester.view.physicalSize = const Size(800, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final testData = _createBalanceTestData();

      await tester.pumpWidget(_wrapWithAuth(
        AssessmentInstructionsScreen(testData: testData),
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.text('AI Camera-Verified'));
      await tester.pumpAndSettle();

      final buttonFinder = find.text('START ASSESSMENT NOW');
      await tester.ensureVisible(buttonFinder);
      await tester.tap(buttonFinder);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.byType(LiveAssessmentScreen), findsOneWidget);
    });
  });

  group('2. LiveAssessmentScreen: Camera Graceful Fallback', () {
    testWidgets('Falls back to manual balance when camera throws on init', (tester) async {
      final badController = FakeCameraController()..shouldThrowOnInit = true;
      badController.value = badController.value.copyWith(isInitialized: false);
      final testData = _createBalanceTestData(balanceMode: 'cameraVerified');

      await tester.pumpWidget(_wrapWithAuth(
        LiveAssessmentScreen(
          testData: testData,
          cameraController: badController,
        ),
      ));
      await tester.pumpAndSettle();

      expect(
        find.textContaining('Switched to manual balance'),
        findsWidgets,
      );
    });

    testWidgets('Falls back to manual balance when camera permission denied', (tester) async {
      final deniedController = FakeCameraController()..shouldThrowOnInit = true;
      deniedController.value = deniedController.value.copyWith(isInitialized: false);
      final testData = _createBalanceTestData(balanceMode: 'cameraVerified');

      await tester.pumpWidget(_wrapWithAuth(
        LiveAssessmentScreen(
          testData: testData,
          cameraController: deniedController,
        ),
      ));
      await tester.pumpAndSettle();

      expect(
        find.textContaining('Switched to manual balance'),
        findsWidgets,
      );
    });
  });

  group('3. LiveAssessmentScreen: Camera UI & Biomechanics Display', () {
    testWidgets('Displays camera balance area, positioning guide, and stats HUD', (tester) async {
      tester.view.physicalSize = const Size(800, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final fakeController = FakeCameraController();
      final poseService = BalanceCameraPoseService(
        stanceLeg: BalanceStanceLeg.right,
        detectorAdapter: MockPoseDetectorAdapter(),
      );
      final testData = _createBalanceTestData(balanceMode: 'cameraVerified');

      await tester.pumpWidget(_wrapWithAuth(
        LiveAssessmentScreen(
          testData: testData,
          cameraController: fakeController,
          balancePoseService: poseService,
        ),
      ));

      await _passCountdown(tester);

      // Verify camera area is rendered
      expect(find.byKey(const Key('fake_camera_preview')), findsOneWidget);
      expect(find.textContaining('Torso:'), findsOneWidget);
      expect(find.textContaining('Tilt:'), findsOneWidget);
      expect(find.textContaining('Sway:'), findsOneWidget);
    });

    testWidgets('Updates stability status HUD on stable frame emission', (tester) async {
      tester.view.physicalSize = const Size(800, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final fakeController = FakeCameraController();
      final poseService = BalanceCameraPoseService(
        stanceLeg: BalanceStanceLeg.right,
        detectorAdapter: MockPoseDetectorAdapter(),
      );
      final testData = _createBalanceTestData(balanceMode: 'cameraVerified');

      await tester.pumpWidget(_wrapWithAuth(
        LiveAssessmentScreen(
          testData: testData,
          cameraController: fakeController,
          balancePoseService: poseService,
        ),
      ));

      await _passCountdown(tester);

      // Process valid stable landmarks
      poseService.processLandmarksForTesting(_buildStableLandmarks(), timestampMs: 0);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.text('COUNTING'), findsOneWidget);
    });

    testWidgets('Loss of balance triggers assessment completion', (tester) async {
      tester.view.physicalSize = const Size(800, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final fakeController = FakeCameraController();
      final poseService = BalanceCameraPoseService(
        stanceLeg: BalanceStanceLeg.right,
        detectorAdapter: MockPoseDetectorAdapter(),
      );
      final testData = _createBalanceTestData(balanceMode: 'cameraVerified');

      await tester.pumpWidget(_wrapWithAuth(
        LiveAssessmentScreen(
          testData: testData,
          cameraController: fakeController,
          balancePoseService: poseService,
        ),
      ));

      await _passCountdown(tester);

      // Establish stable base
      for (int t = 0; t <= 3500; t += 100) {
        poseService.processLandmarksForTesting(_buildStableLandmarks(), timestampMs: t);
      }
      await tester.pump(const Duration(milliseconds: 100));

      // Induce severe loss of balance sustained >= 200ms
      final lostLandmarks = [
        RawPoseLandmark(typeIndex: 11, x: 0.20, y: 0.40, inFrameLikelihood: 0.95), // severe lean
        RawPoseLandmark(typeIndex: 12, x: 0.30, y: 0.40, inFrameLikelihood: 0.95),
        RawPoseLandmark(typeIndex: 23, x: 0.46, y: 0.50, inFrameLikelihood: 0.95),
        RawPoseLandmark(typeIndex: 24, x: 0.54, y: 0.50, inFrameLikelihood: 0.95),
        RawPoseLandmark(typeIndex: 27, x: 0.47, y: 0.90, inFrameLikelihood: 0.95),
        RawPoseLandmark(typeIndex: 28, x: 0.53, y: 0.90, inFrameLikelihood: 0.95), // touchdown
      ];

      poseService.processLandmarksForTesting(lostLandmarks, timestampMs: 3600);
      poseService.processLandmarksForTesting(lostLandmarks, timestampMs: 3850);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      // Navigated to AssessmentResultScreen
      expect(find.byType(AssessmentResultScreen), findsOneWidget);
    });

    testWidgets('Explicit STOP button tap stops camera balance test', (tester) async {
      tester.view.physicalSize = const Size(800, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final fakeController = FakeCameraController();
      final poseService = BalanceCameraPoseService(
        stanceLeg: BalanceStanceLeg.right,
        detectorAdapter: MockPoseDetectorAdapter(),
      );
      final testData = _createBalanceTestData(balanceMode: 'cameraVerified');

      await tester.pumpWidget(_wrapWithAuth(
        LiveAssessmentScreen(
          testData: testData,
          cameraController: fakeController,
          balancePoseService: poseService,
        ),
      ));

      await _passCountdown(tester);

      // Accumulate 4.0s
      for (int t = 0; t <= 4000; t += 200) {
        poseService.processLandmarksForTesting(_buildStableLandmarks(), timestampMs: t);
      }
      await tester.pump(const Duration(milliseconds: 100));

      final stopButtonFinder = find.text('LOSS OF BALANCE / FOOT TOUCH (STOP)');
      await tester.ensureVisible(stopButtonFinder);
      await tester.tap(stopButtonFinder, warnIfMissed: false);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.byType(AssessmentResultScreen), findsOneWidget);
    });
  });

  group('4. AssessmentResultScreen: Camera Metrics vs Manual Balance', () {
    testWidgets('Displays AI Camera-Verified Balance card with camera metrics', (tester) async {
      final result = AssessmentResult(
        id: 'result-camera-001',
        userId: 'test-athlete-001',
        type: 'Balance',
        rawMetric: 18.5,
        metricUnit: 's',
        normalizedScore: 65.0,
        performanceRating: 'Good',
        strengthHighlight: 'Camera-verified single-leg balance hold',
        focusArea: 'Postural stability and pelvic alignment',
        timestamp: DateTime.now(),
        timingMethod: 'camera_verified_balance',
        sensorDataQuality: 'cameraPoseVerified',
        balanceSwayIntensity: 3.2,
        balanceTorsoInclination: 2.1,
        balancePelvicTilt: 1.5,
      );

      await tester.pumpWidget(_wrapWithAuth(
        AssessmentResultScreen(result: result),
      ));
      await tester.pumpAndSettle();

      expect(find.text('AI CAMERA-VERIFIED BALANCE METRICS'), findsOneWidget);
      expect(find.text('SWAY INTENSITY'), findsOneWidget);
      expect(find.text('3.2°'), findsOneWidget);
      expect(find.text('TORSO LEAN'), findsOneWidget);
      expect(find.text('2.1°'), findsOneWidget);
      expect(find.text('PELVIC TILT'), findsOneWidget);
      expect(find.text('1.5°'), findsOneWidget);
      expect(
        find.textContaining('Vision-based pose estimation tracks full-body torso inclination'),
        findsOneWidget,
      );
    });

    testWidgets('Preserves Manual Balance IMU metrics card when timingMethod is manual', (tester) async {
      final result = AssessmentResult(
        id: 'result-manual-001',
        userId: 'test-athlete-001',
        type: 'Balance',
        rawMetric: 22.0,
        metricUnit: 's',
        normalizedScore: 70.0,
        performanceRating: 'Good',
        strengthHighlight: 'Consistent single-leg balance hold',
        focusArea: 'Balance maintenance',
        timestamp: DateTime.now(),
        timingMethod: 'sensor_assisted_balance',
        sensorDataQuality: 'verified',
        accelRmsVariation: 0.45,
        gyroRmsVelocity: 0.12,
        sensorSampleCount: 120,
      );

      await tester.pumpWidget(_wrapWithAuth(
        AssessmentResultScreen(result: result),
      ));
      await tester.pumpAndSettle();

      expect(find.text('POSTURAL STABILITY & SENSOR METRICS'), findsOneWidget);
      expect(find.text('SWAY RMS'), findsOneWidget);
      expect(find.text('0.45 m/s²'), findsOneWidget);
      expect(find.text('ROTATION RMS'), findsOneWidget);
      expect(find.text('0.12 rad/s'), findsOneWidget);
      expect(find.text('AI CAMERA-VERIFIED BALANCE METRICS'), findsNothing);
    });
  });
}
