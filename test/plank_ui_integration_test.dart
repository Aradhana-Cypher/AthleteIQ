import 'package:athlete_iq/core/services/auth_service.dart';
import 'package:athlete_iq/core/services/plank_camera_pose_service.dart';
import 'package:athlete_iq/core/services/plank_pose_detection_adapter.dart';
import 'package:athlete_iq/core/services/plank_posture_service.dart';
import 'package:athlete_iq/core/services/plank_posture_state_machine.dart';
import 'package:athlete_iq/features/assessment/assessment_instructions_screen.dart';
import 'package:athlete_iq/features/assessment/assessment_result_screen.dart';
import 'package:athlete_iq/features/assessment/live_assessment_screen.dart';
import 'package:athlete_iq/models/athlete_profile.dart';
import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

// ---------------------------------------------------------------------------
// Batch 3A-4: Camera-Verified Plank Integration Test Suite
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
                  sensorOrientation: 90,
                ),
              ).copyWith(
                isInitialized: true,
                deviceOrientation: DeviceOrientation.portraitUp,
                previewSize: const Size(640, 480),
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
        sensorOrientation: 90,
      );

  @override
  Widget buildPreview() {
    return const SizedBox(
      key: Key('fake_camera_preview'),
      width: 320,
      height: 240,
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
    athleticGoal: 'Core Endurance',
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

Map<String, dynamic> _createPlankTestData({String plankMode = 'manualStopwatch'}) {
  return {
    'type': 'Endurance',
    'title': '❤️ Forearm Plank Hold',
    'duration': '2 - 5 mins',
    'target': 'Core Endurance & Alignment',
    'icon': Icons.favorite_rounded,
    'color': const Color(0xFFEF4444),
    'metricUnit': 'seconds',
    'enduranceProtocol': 'plank',
    'plankMode': plankMode,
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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('1. AssessmentInstructionsScreen: Plank Mode Selection', () {
    testWidgets('Defaults to Manual Stopwatch and displays both options', (tester) async {
      final testData = _createPlankTestData();

      await tester.pumpWidget(_wrapWithAuth(
        AssessmentInstructionsScreen(testData: testData),
      ));
      await tester.pumpAndSettle();

      expect(find.text('Plank Timing & Posture Verification Mode'), findsOneWidget);
      expect(find.text('Manual Stopwatch'), findsOneWidget);
      expect(find.text('AI Camera-Verified'), findsOneWidget);
      expect(find.text('Self-timed hold with manual STOP tap'), findsOneWidget);
    });

    testWidgets('Tapping AI Camera-Verified selects it and updates protocol description', (tester) async {
      final testData = _createPlankTestData();

      await tester.pumpWidget(_wrapWithAuth(
        AssessmentInstructionsScreen(testData: testData),
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.text('AI Camera-Verified'));
      await tester.pumpAndSettle();

      expect(
        find.textContaining('AI Camera-Verified Forearm Plank hold'),
        findsOneWidget,
      );
    });

    testWidgets('Starting assessment with Camera-Verified carries plankMode in route data', (tester) async {
      tester.view.physicalSize = const Size(800, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final testData = _createPlankTestData();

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
    testWidgets('Falls back to manual stopwatch when camera throws on init', (tester) async {
      final badController = FakeCameraController()..shouldThrowOnInit = true;
      badController.value = badController.value.copyWith(isInitialized: false);

      final testData = _createPlankTestData(plankMode: 'cameraVerified');

      await tester.pumpWidget(_wrapWithAuth(
        LiveAssessmentScreen(
          testData: testData,
          cameraController: badController,
        ),
      ));
      await tester.pumpAndSettle();

      expect(
        find.textContaining('Switched to manual stopwatch'),
        findsWidgets,
      );
    });
  });

  group('3. LiveAssessmentScreen: Live Camera UI & Posture HUD', () {
    testWidgets('Renders camera viewfinder, hold timer, and guidance banners', (tester) async {
      final fakeController = FakeCameraController();
      final poseService = PlankCameraPoseService(
        detectorAdapter: MockPoseDetectorAdapter(),
      );

      final testData = _createPlankTestData(plankMode: 'cameraVerified');

      await tester.pumpWidget(_wrapWithAuth(
        LiveAssessmentScreen(
          testData: testData,
          cameraController: fakeController,
          plankPoseService: poseService,
        ),
      ));

      await _passCountdown(tester);

      expect(find.byKey(const Key('fake_camera_preview')), findsOneWidget);
      expect(find.text('FINISH CAMERA PLANK HOLD (STOP)'), findsOneWidget);
      expect(find.textContaining('Faults:'), findsOneWidget);
    });

    testWidgets('Snapshot state updates timer and color-coded status banners', (tester) async {
      final fakeController = FakeCameraController();
      final poseService = PlankCameraPoseService(
        detectorAdapter: MockPoseDetectorAdapter(),
      );
      final testData = _createPlankTestData(plankMode: 'cameraVerified');

      await tester.pumpWidget(_wrapWithAuth(
        LiveAssessmentScreen(
          testData: testData,
          cameraController: fakeController,
          plankPoseService: poseService,
        ),
      ));

      await _passCountdown(tester);

      const good = PlankPoseLandmarks(
        shoulder: NormalizedLandmark(x: 0.20, y: 0.50, confidence: 0.95),
        hip: NormalizedLandmark(x: 0.50, y: 0.50, confidence: 0.95),
        ankle: NormalizedLandmark(x: 0.80, y: 0.50, confidence: 0.95),
      );

      poseService.processExtractedLandmarksForTesting(good, timestampMs: 0);
      poseService.processExtractedLandmarksForTesting(good, timestampMs: 5000);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.text('5.0'), findsOneWidget);
      expect(find.text('COUNTING'), findsOneWidget);

      const sag = PlankPoseLandmarks(
        shoulder: NormalizedLandmark(x: 0.20, y: 0.50, confidence: 0.95),
        hip: NormalizedLandmark(x: 0.50, y: 0.35, confidence: 0.95),
        ankle: NormalizedLandmark(x: 0.80, y: 0.50, confidence: 0.95),
      );
      poseService.processExtractedLandmarksForTesting(sag, timestampMs: 5500);
      poseService.processExtractedLandmarksForTesting(sag, timestampMs: 6000);
      poseService.processExtractedLandmarksForTesting(sag, timestampMs: 6500);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.text('POSTURE FAULT'), findsWidgets);
      expect(find.text('OFFICIAL TIMER PAUSED'), findsOneWidget);
      expect(find.text('PAUSED'), findsWidgets);
    });
  });

  group('4. LiveAssessmentScreen: Voluntary Stop & Result Routing', () {
    testWidgets('Voluntary finish under 15s produces Incomplete result', (tester) async {
      final fakeController = FakeCameraController();
      final poseService = PlankCameraPoseService(
        detectorAdapter: MockPoseDetectorAdapter(),
      );
      final testData = _createPlankTestData(plankMode: 'cameraVerified');

      await tester.pumpWidget(_wrapWithAuth(
        LiveAssessmentScreen(
          testData: testData,
          cameraController: fakeController,
          plankPoseService: poseService,
        ),
      ));

      await _passCountdown(tester);

      const good = PlankPoseLandmarks(
        shoulder: NormalizedLandmark(x: 0.20, y: 0.50, confidence: 0.95),
        hip: NormalizedLandmark(x: 0.50, y: 0.50, confidence: 0.95),
        ankle: NormalizedLandmark(x: 0.80, y: 0.50, confidence: 0.95),
      );
      poseService.processExtractedLandmarksForTesting(good, timestampMs: 0);
      poseService.processExtractedLandmarksForTesting(good, timestampMs: 8000);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      await tester.tap(find.text('FINISH CAMERA PLANK HOLD (STOP)'));
      for (int i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      await tester.pumpAndSettle();

      expect(find.byType(AssessmentResultScreen), findsOneWidget);
      expect(find.text('INCOMPLETE'), findsWidgets);
    });

    testWidgets('Voluntary finish at or above 15s produces completed camera_verified_plank result', (tester) async {
      final fakeController = FakeCameraController();
      final poseService = PlankCameraPoseService(
        detectorAdapter: MockPoseDetectorAdapter(),
      );
      final testData = _createPlankTestData(plankMode: 'cameraVerified');

      await tester.pumpWidget(_wrapWithAuth(
        LiveAssessmentScreen(
          testData: testData,
          cameraController: fakeController,
          plankPoseService: poseService,
        ),
      ));

      await _passCountdown(tester);

      const good = PlankPoseLandmarks(
        shoulder: NormalizedLandmark(x: 0.20, y: 0.50, confidence: 0.95),
        hip: NormalizedLandmark(x: 0.50, y: 0.50, confidence: 0.95),
        ankle: NormalizedLandmark(x: 0.80, y: 0.50, confidence: 0.95),
      );
      poseService.processExtractedLandmarksForTesting(good, timestampMs: 0);
      poseService.processExtractedLandmarksForTesting(good, timestampMs: 25000);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      await tester.tap(find.text('FINISH CAMERA PLANK HOLD (STOP)'));
      for (int i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      await tester.pumpAndSettle();

      expect(find.byType(AssessmentResultScreen), findsOneWidget);
      expect(find.textContaining('25.0'), findsWidgets);
      expect(find.textContaining('Camera-Verified'), findsWidgets);
    });
  });

  group('5. LiveAssessmentScreen: Lifecycle & Cleanup', () {
    testWidgets('Backgrounding app notifies camera interrupted', (tester) async {
      final fakeController = FakeCameraController();
      final poseService = PlankCameraPoseService(
        detectorAdapter: MockPoseDetectorAdapter(),
      );
      final testData = _createPlankTestData(plankMode: 'cameraVerified');

      await tester.pumpWidget(_wrapWithAuth(
        LiveAssessmentScreen(
          testData: testData,
          cameraController: fakeController,
          plankPoseService: poseService,
        ),
      ));

      await _passCountdown(tester);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();

      expect(poseService.hasCameraInterrupted, isTrue);
      expect(poseService.stateMachine.sessionState, PlankSessionState.cameraInterrupted);
    });
  });
}
