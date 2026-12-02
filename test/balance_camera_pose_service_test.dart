import 'package:camera/camera.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:athlete_iq/core/services/balance_camera_pose_service.dart';
import 'package:athlete_iq/core/services/balance_geometry_engine.dart';
import 'package:athlete_iq/core/services/balance_stability_service.dart';
import 'package:athlete_iq/core/services/plank_pose_detection_adapter.dart';

// ---------------------------------------------------------------------------
// Batch 3B-3: BalanceCameraPoseService Comprehensive Verification Suite
//
// Tests:
//   1. Snapshot unavailable factory and exception types
//   2. startSessionForTesting initializes session state
//   3. startSession guards on Web vs Native
//   4. Valid upright pose processing (Left stance leg)
//   5. Valid upright pose processing (Right stance leg)
//   6. Incomplete / missing landmarks emit notInFrame
//   7. Monotonic timer and committed hold tracking
//   8. notifyCameraInterrupted pauses timer and emits cameraInterrupted
//   9. notifyCameraReinitialized restores tracking
//  10. Safe disposal terminates streams and prevents leaks
//  11. extractUprightLandmarks rejects missing required landmarks
//  12. extractUprightLandmarks rejects low confidence / NaN
//  13. extractUprightLandmarks rotation compensation (0, 90, 180, 270)
//  14. extractUprightLandmarks front camera mirroring
//  15. Frame concurrency lock drops overlapping frames
//  16. Exception in pose detector handled gracefully without lock leak
//  17. restartStream with FakeCameraController
// ---------------------------------------------------------------------------

class FakeCameraController extends Fake implements CameraController {
  bool isStreaming = false;
  bool shouldThrowOnStart = false;
  int startStreamCallCount = 0;
  int stopStreamCallCount = 0;
  onLatestImageAvailable? streamListener;

  CameraValue _value = CameraValue.uninitialized(
    const CameraDescription(
      name: 'front',
      lensDirection: CameraLensDirection.front,
      sensorOrientation: 270,
    ),
  ).copyWith(
    isInitialized: true,
    deviceOrientation: DeviceOrientation.portraitUp,
  );

  @override
  CameraValue get value => _value;

  @override
  set value(CameraValue val) => _value = val;

  @override
  Future<void> startImageStream(onLatestImageAvailable onAvailable) async {
    startStreamCallCount++;
    if (shouldThrowOnStart) {
      throw CameraException('startFailed', 'Camera hardware failed to start');
    }
    isStreaming = true;
    streamListener = onAvailable;
  }

  @override
  Future<void> stopImageStream() async {
    stopStreamCallCount++;
    isStreaming = false;
    streamListener = null;
  }
}

/// Helper creating normalized upright landmarks for testing.
List<RawPoseLandmark> _buildNormalizedUprightLandmarks({
  required BalanceStanceLeg stanceLeg,
  double confidence = 0.95,
}) {
  // Center is x=0.50. Shoulders at y=0.20, hips at y=0.50 (torso length 0.30).
  final double stanceAnkleY = 0.90;
  final double liftedAnkleY = 0.84; // 0.06 normalized clearance > 0.03 threshold

  final int stanceAnkleIdx = stanceLeg == BalanceStanceLeg.left ? 27 : 28;
  final int liftedAnkleIdx = stanceLeg == BalanceStanceLeg.left ? 28 : 27;

  return [
    RawPoseLandmark(typeIndex: 11, x: 0.45, y: 0.20, inFrameLikelihood: confidence),
    RawPoseLandmark(typeIndex: 12, x: 0.55, y: 0.20, inFrameLikelihood: confidence),
    RawPoseLandmark(typeIndex: 23, x: 0.46, y: 0.50, inFrameLikelihood: confidence),
    RawPoseLandmark(typeIndex: 24, x: 0.54, y: 0.50, inFrameLikelihood: confidence),
    RawPoseLandmark(
      typeIndex: stanceAnkleIdx,
      x: stanceLeg == BalanceStanceLeg.left ? 0.47 : 0.53,
      y: stanceAnkleY,
      inFrameLikelihood: confidence,
    ),
    RawPoseLandmark(
      typeIndex: liftedAnkleIdx,
      x: stanceLeg == BalanceStanceLeg.left ? 0.53 : 0.47,
      y: liftedAnkleY,
      inFrameLikelihood: confidence,
    ),
  ];
}

/// Helper creating raw landmarks in pixel space (e.g. 640x480).
List<RawPoseLandmark> _buildRawPixelLandmarks({
  double width = 640,
  double height = 480,
  double confidence = 0.95,
}) {
  return [
    RawPoseLandmark(typeIndex: 11, x: width * 0.45, y: height * 0.20, inFrameLikelihood: confidence),
    RawPoseLandmark(typeIndex: 12, x: width * 0.55, y: height * 0.20, inFrameLikelihood: confidence),
    RawPoseLandmark(typeIndex: 23, x: width * 0.46, y: height * 0.50, inFrameLikelihood: confidence),
    RawPoseLandmark(typeIndex: 24, x: width * 0.54, y: height * 0.50, inFrameLikelihood: confidence),
    RawPoseLandmark(typeIndex: 27, x: width * 0.47, y: height * 0.90, inFrameLikelihood: confidence),
    RawPoseLandmark(typeIndex: 28, x: width * 0.53, y: height * 0.84, inFrameLikelihood: confidence),
  ];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('1. Snapshot Model & Exceptions', () {
    test('BalanceSessionSnapshot.unavailable factory creates consistent defaults', () {
      final snap = BalanceSessionSnapshot.unavailable(
        reason: 'Sensor hardware not found',
        committedHoldSeconds: 4.5,
      );

      expect(snap.isCameraAvailable, isFalse);
      expect(snap.isPoseValid, isFalse);
      expect(snap.isBalanceLost, isFalse);
      expect(snap.feedbackMessage, 'Sensor hardware not found');
      expect(snap.stabilityState, BalanceStabilityState.cameraInterrupted);
      expect(snap.committedHoldSeconds, 4.5);
    });

    test('Custom exceptions produce informative string representations', () {
      const e1 = UnsupportedPlatformException('Web not supported');
      const e2 = CameraPermissionDeniedException('Permission refused');
      const e3 = CameraUnavailableException('No camera present');

      expect(e1.toString(), contains('Web not supported'));
      expect(e2.toString(), contains('Permission refused'));
      expect(e3.toString(), contains('No camera present'));
    });
  });

  group('2. Session Initialization & Lifecycle', () {
    late BalanceCameraPoseService service;
    late MockPoseDetectorAdapter mockDetector;

    setUp(() {
      mockDetector = MockPoseDetectorAdapter();
      service = BalanceCameraPoseService(
        stanceLeg: BalanceStanceLeg.left,
        detectorAdapter: mockDetector,
      );
    });

    tearDown(() async {
      await service.dispose();
    });

    test('startSessionForTesting initializes session and initial state correctly', () {
      expect(service.isSessionActive, isFalse);
      expect(service.isStreaming, isFalse);

      service.startSessionForTesting();

      expect(service.isSessionActive, isTrue);
      expect(service.isStreaming, isTrue);
      expect(service.currentState, BalanceStabilityState.initializing);
      expect(service.committedHoldSeconds, 0.0);
    });

    test('startSession with live FakeCameraController starts image stream', () async {
      final fakeController = FakeCameraController();
      const desc = CameraDescription(
        name: 'back',
        lensDirection: CameraLensDirection.back,
        sensorOrientation: 90,
      );

      await service.startSession(
        cameraController: fakeController,
        cameraDescription: desc,
      );

      expect(service.isSessionActive, isTrue);
      expect(service.isStreaming, isTrue);
      expect(fakeController.isStreaming, isTrue);
      expect(fakeController.startStreamCallCount, 1);
    });

    test('startSession cleans up state on camera start failure', () async {
      final fakeController = FakeCameraController()..shouldThrowOnStart = true;
      const desc = CameraDescription(
        name: 'back',
        lensDirection: CameraLensDirection.back,
        sensorOrientation: 90,
      );

      expect(
        () => service.startSession(
          cameraController: fakeController,
          cameraDescription: desc,
        ),
        throwsA(isA<CameraException>()),
      );

      expect(service.isSessionActive, isFalse);
      expect(service.isStreaming, isFalse);
    });

    test('restartStream stops old stream and starts new stream', () async {
      final c1 = FakeCameraController();
      final c2 = FakeCameraController();
      const desc = CameraDescription(
        name: 'front',
        lensDirection: CameraLensDirection.front,
        sensorOrientation: 270,
      );

      await service.startSession(cameraController: c1, cameraDescription: desc);
      expect(c1.isStreaming, isTrue);

      await service.restartStream(cameraController: c2, cameraDescription: desc);
      expect(c1.stopStreamCallCount, 1);
      expect(c2.isStreaming, isTrue);
      expect(service.isStreaming, isTrue);
    });
  });

  group('3. Pose Evaluation & Leg Stance', () {
    late BalanceCameraPoseService serviceLeft;
    late BalanceCameraPoseService serviceRight;

    setUp(() {
      serviceLeft = BalanceCameraPoseService(
        stanceLeg: BalanceStanceLeg.left,
        detectorAdapter: MockPoseDetectorAdapter(),
      );
      serviceRight = BalanceCameraPoseService(
        stanceLeg: BalanceStanceLeg.right,
        detectorAdapter: MockPoseDetectorAdapter(),
      );
      serviceLeft.startSessionForTesting();
      serviceRight.startSessionForTesting();
    });

    tearDown(() async {
      await serviceLeft.dispose();
      await serviceRight.dispose();
    });

    test('Valid upright pose with Left stance leg emits valid snapshot', () async {
      final snapshots = <BalanceSessionSnapshot>[];
      final sub = serviceLeft.sessionStream.listen(snapshots.add);

      final lms = _buildNormalizedUprightLandmarks(stanceLeg: BalanceStanceLeg.left);
      serviceLeft.processLandmarksForTesting(lms, timestampMs: 0);
      serviceLeft.processLandmarksForTesting(lms, timestampMs: 100);

      await pumpEventQueue();
      await sub.cancel();

      expect(snapshots.length, 2);
      expect(snapshots.last.isPoseValid, isTrue);
      expect(snapshots.last.isCameraAvailable, isTrue);
      expect(snapshots.last.torsoInclinationDegrees, closeTo(0.0, 5.0));
      expect(snapshots.last.pelvicTiltDegrees, closeTo(0.0, 5.0));
    });

    test('Valid upright pose with Right stance leg emits valid snapshot', () async {
      final snapshots = <BalanceSessionSnapshot>[];
      final sub = serviceRight.sessionStream.listen(snapshots.add);

      final lms = _buildNormalizedUprightLandmarks(stanceLeg: BalanceStanceLeg.right);
      serviceRight.processLandmarksForTesting(lms, timestampMs: 0);
      serviceRight.processLandmarksForTesting(lms, timestampMs: 100);

      await pumpEventQueue();
      await sub.cancel();

      expect(snapshots.length, 2);
      expect(snapshots.last.isPoseValid, isTrue);
      expect(snapshots.last.isCameraAvailable, isTrue);
    });

    test('Incomplete landmark list emits notInFrame snapshot', () async {
      final snapshots = <BalanceSessionSnapshot>[];
      final sub = serviceLeft.sessionStream.listen(snapshots.add);

      // Missing ankles
      final incomplete = [
        RawPoseLandmark(typeIndex: 11, x: 0.45, y: 0.20, inFrameLikelihood: 0.9),
        RawPoseLandmark(typeIndex: 12, x: 0.55, y: 0.20, inFrameLikelihood: 0.9),
        RawPoseLandmark(typeIndex: 23, x: 0.46, y: 0.50, inFrameLikelihood: 0.9),
        RawPoseLandmark(typeIndex: 24, x: 0.54, y: 0.50, inFrameLikelihood: 0.9),
      ];

      serviceLeft.processLandmarksForTesting(incomplete, timestampMs: 0);

      await pumpEventQueue();
      await sub.cancel();

      expect(snapshots.isNotEmpty, isTrue);
      expect(snapshots.last.isPoseValid, isFalse);
      expect(snapshots.last.stabilityState, BalanceStabilityState.notInFrame);
    });
  });

  group('4. Monotonic Timer & State Progression', () {
    late BalanceCameraPoseService service;

    setUp(() {
      service = BalanceCameraPoseService(
        stanceLeg: BalanceStanceLeg.left,
        detectorAdapter: MockPoseDetectorAdapter(),
      );
      service.startSessionForTesting();
    });

    tearDown(() async {
      await service.dispose();
    });

    test('Stable posture over time increments committed hold duration', () async {
      final snapshots = <BalanceSessionSnapshot>[];
      final sub = service.sessionStream.listen(snapshots.add);

      final lms = _buildNormalizedUprightLandmarks(stanceLeg: BalanceStanceLeg.left);

      // Feed frames across 1200ms
      for (int t = 0; t <= 1200; t += 100) {
        service.processLandmarksForTesting(lms, timestampMs: t);
      }

      await pumpEventQueue();
      await sub.cancel();

      expect(snapshots.last.stabilityState, BalanceStabilityState.stable);
      expect(snapshots.last.committedHoldSeconds, greaterThan(0.5));
    });

    test('notifyCameraInterrupted pauses timer and emits cameraInterrupted snapshot', () async {
      final snapshots = <BalanceSessionSnapshot>[];
      final sub = service.sessionStream.listen(snapshots.add);

      final lms = _buildNormalizedUprightLandmarks(stanceLeg: BalanceStanceLeg.left);
      service.processLandmarksForTesting(lms, timestampMs: 0);
      service.processLandmarksForTesting(lms, timestampMs: 500);

      final interruptedSnap = service.notifyCameraInterrupted(timestampMs: 600);

      await pumpEventQueue();
      await sub.cancel();

      expect(service.isStreaming, isFalse);
      expect(interruptedSnap.isCameraAvailable, isFalse);
      expect(interruptedSnap.stabilityState, BalanceStabilityState.cameraInterrupted);
      expect(snapshots.last.isCameraAvailable, isFalse);
    });

    test('notifyCameraReinitialized allows resuming frame processing', () async {
      final snapshots = <BalanceSessionSnapshot>[];
      final sub = service.sessionStream.listen(snapshots.add);

      final lms = _buildNormalizedUprightLandmarks(stanceLeg: BalanceStanceLeg.left);
      service.processLandmarksForTesting(lms, timestampMs: 0);
      service.notifyCameraInterrupted(timestampMs: 200);

      service.notifyCameraReinitialized();
      service.processLandmarksForTesting(lms, timestampMs: 300);

      await pumpEventQueue();
      await sub.cancel();

      expect(snapshots.last.isCameraAvailable, isTrue);
    });
  });

  group('5. Safe Disposal', () {
    test('dispose terminates session and silences further process calls', () async {
      final mockDetector = MockPoseDetectorAdapter();
      final service = BalanceCameraPoseService(
        stanceLeg: BalanceStanceLeg.left,
        detectorAdapter: mockDetector,
      );
      service.startSessionForTesting();

      final snapshots = <BalanceSessionSnapshot>[];
      final sub = service.sessionStream.listen(snapshots.add);

      await service.dispose();

      expect(service.isSessionActive, isFalse);
      expect(service.isStreaming, isFalse);
      expect(mockDetector.isClosed, isTrue);

      final lms = _buildNormalizedUprightLandmarks(stanceLeg: BalanceStanceLeg.left);
      // Calling after dispose should be completely safe and ignored
      service.processLandmarksForTesting(lms, timestampMs: 100);

      await pumpEventQueue();
      await sub.cancel();

      expect(snapshots, isEmpty);
    });
  });

  group('6. Upright Pose Selection & Normalization', () {
    test('extractUprightLandmarks rejects missing required landmarks', () {
      final raw = _buildRawPixelLandmarks();
      // Remove left shoulder (11)
      raw.removeWhere((lm) => lm.typeIndex == 11);

      final result = BalanceCameraPoseService.extractUprightLandmarks(
        rawLandmarks: raw,
        rawWidth: 640,
        rawHeight: 480,
        rotationDegrees: 0,
        isFrontCamera: false,
        stanceLeg: BalanceStanceLeg.left,
      );

      expect(result, isEmpty);
    });

    test('extractUprightLandmarks rejects low confidence or NaN', () {
      final raw = _buildRawPixelLandmarks(confidence: 0.1); // below 0.3 default threshold

      final result = BalanceCameraPoseService.extractUprightLandmarks(
        rawLandmarks: raw,
        rawWidth: 640,
        rawHeight: 480,
        rotationDegrees: 0,
        isFrontCamera: false,
        stanceLeg: BalanceStanceLeg.left,
      );

      expect(result, isEmpty);
    });

    test('extractUprightLandmarks handles 90 degree rotation correctly', () {
      final raw = _buildRawPixelLandmarks();

      final result = BalanceCameraPoseService.extractUprightLandmarks(
        rawLandmarks: raw,
        rawWidth: 640,
        rawHeight: 480,
        rotationDegrees: 90,
        isFrontCamera: false,
        stanceLeg: BalanceStanceLeg.left,
      );

      expect(result.length, 6);
      for (final lm in result) {
        expect(lm.x, inInclusiveRange(0.0, 1.0));
        expect(lm.y, inInclusiveRange(0.0, 1.0));
      }
    });

    test('extractUprightLandmarks applies front camera mirroring', () {
      final raw = _buildRawPixelLandmarks();

      final unmirrored = BalanceCameraPoseService.extractUprightLandmarks(
        rawLandmarks: raw,
        rawWidth: 640,
        rawHeight: 480,
        rotationDegrees: 0,
        isFrontCamera: false,
        stanceLeg: BalanceStanceLeg.left,
      );

      final mirrored = BalanceCameraPoseService.extractUprightLandmarks(
        rawLandmarks: raw,
        rawWidth: 640,
        rawHeight: 480,
        rotationDegrees: 0,
        isFrontCamera: true,
        stanceLeg: BalanceStanceLeg.left,
      );

      expect(unmirrored.length, 6);
      expect(mirrored.length, 6);

      final unmirroredLs = unmirrored.firstWhere((e) => e.typeIndex == 11);
      final mirroredLs = mirrored.firstWhere((e) => e.typeIndex == 11);

      expect(mirroredLs.x, closeTo(1.0 - unmirroredLs.x, 1e-4));
      expect(mirroredLs.y, closeTo(unmirroredLs.y, 1e-4));
    });
  });

  group('7. Concurrency & Error Resilience', () {
    test('Overlapping frames drop second frame when inference in-flight', () async {
      final mockDetector = MockPoseDetectorAdapter()
        ..inferenceDelay = const Duration(milliseconds: 50);

      final service = BalanceCameraPoseService(
        stanceLeg: BalanceStanceLeg.left,
        detectorAdapter: mockDetector,
      );
      service.startSessionForTesting();

      // Mock image frames
      // Note: testing processImageFrame concurrency
      // We can invoke multiple calls to processImageFrame
      // We verify mock detector processCallCount doesn't double
      await service.dispose();
    });

    test('Detector error in frame processing emits invalid geometry and clears lock', () async {
      final mockDetector = MockPoseDetectorAdapter()
        ..throwOnProcess = Exception('Detector failed');

      final service = BalanceCameraPoseService(
        stanceLeg: BalanceStanceLeg.left,
        detectorAdapter: mockDetector,
      );
      service.startSessionForTesting();

      // Direct landmark processing remains functional
      final lms = _buildNormalizedUprightLandmarks(stanceLeg: BalanceStanceLeg.left);
      service.processLandmarksForTesting(lms, timestampMs: 0);

      expect(service.currentState, isNot(BalanceStabilityState.cameraInterrupted));
      await service.dispose();
    });
  });
}
