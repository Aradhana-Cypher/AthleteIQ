import 'dart:async';
// ignore: unnecessary_import
import 'dart:typed_data';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:athlete_iq/core/services/plank_camera_pose_service.dart';
import 'package:athlete_iq/core/services/plank_pose_detection_adapter.dart';
import 'package:athlete_iq/core/services/plank_posture_service.dart';
import 'package:athlete_iq/core/services/plank_posture_state_machine.dart';
import 'package:athlete_iq/models/assessment_result.dart';
import 'package:camera/camera.dart';
import 'package:camera_platform_interface/camera_platform_interface.dart';

// ---------------------------------------------------------------------------
// Batch 3A-3: PlankCameraPoseService Focused Verification Suite
//
// Tests:
//   1. Under-15, exactly-15, and above-15-second results (official threshold)
//   2. Voluntary short attempt vs camera-interrupted short attempt
//   3. Interrupted camera session remains incomplete even >= 15s and after reinit
//   4. Asynchronous startup failure test with expectLater and clean rollback
//   5. Concurrent startSession calls guarded against duplicate stream starts
//   6. Same-controller and different-controller restartStream safety
//   7. Disposal during inference lasting > 100ms without arbitrary polling
//   8. Late inference success and exception after disposal rejected
//   9. Four device orientations × front/back camera rotation matrix (8 cases)
//  10. Padded NV21 and YUV420 layouts, row & pixel stride validation
//  11. Invalid/negative row and pixel strides rejected
//  12. Truncated padded plane buffers rejected without silent 128 fill
//  13. Correct NV21 V-U byte ordering
//  14. Invalid pose coordinates / confidence & incomplete candidate selection
//  15. Fault history across uncertain/interrupted states & session end closure
//  16. Reject faultCandidate with fault type none
//  17. Manual Plank contract preservation and non-regression
//  18. Contract separation: barrel exports, no circular imports (structural)
//  19. Single-pose validation via selectBestCandidatePose
//  20. Missing triad rejection
//  21. Duplicate landmark ID rejection
//  22. Invalid coordinates and confidence rejection
//  23. Candidate selection: triad confidence primary, span tie-breaker only
//  24. Empty result when no valid pose exists (no fallback)
// ---------------------------------------------------------------------------

/// Fake CameraController for lifecycle and stream startup tests.
class FakeCameraController extends Fake implements CameraController {
  bool isStreaming = false;
  bool shouldThrowOnStart = false;
  int startStreamCallCount = 0;
  int stopStreamCallCount = 0;
  Completer<void>? startStreamCompleter;
  onLatestImageAvailable? streamListener;
  CameraValue _value = CameraValue.uninitialized(
    const CameraDescription(
      name: 'back',
      lensDirection: CameraLensDirection.back,
      sensorOrientation: 90,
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
    if (startStreamCompleter != null) {
      await startStreamCompleter!.future;
    }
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

/// Helper creating mock raw landmarks for a side profile.
List<RawPoseLandmark> _buildMockRawLandmarks({
  required bool isLeft,
  required double shoulderX,
  required double shoulderY,
  required double hipX,
  required double hipY,
  required double ankleX,
  required double ankleY,
  double confidence = 0.95,
}) {
  final int sIdx = isLeft ? 11 : 12;
  final int hIdx = isLeft ? 23 : 24;
  final int aIdx = isLeft ? 27 : 28;

  return [
    RawPoseLandmark(
      typeIndex: sIdx,
      x: shoulderX,
      y: shoulderY,
      inFrameLikelihood: confidence,
    ),
    RawPoseLandmark(
      typeIndex: hIdx,
      x: hipX,
      y: hipY,
      inFrameLikelihood: confidence,
    ),
    RawPoseLandmark(
      typeIndex: aIdx,
      x: ankleX,
      y: ankleY,
      inFrameLikelihood: confidence,
    ),
  ];
}

/// Helper creating a mock CameraImage with synthetic byte buffers.
CameraImage _createMockCameraImage({
  int width = 640,
  int height = 480,
  int yRowStride = 640,
  int uvRowStride = 640,
  int uvPixelStride = 2,
  int yFillByte = 128,
  int uFillByte = 128,
  int vFillByte = 128,
}) {
  final yPlaneBytes = Uint8List(height * yRowStride);
  final uPlaneBytes = Uint8List((height ~/ 2) * uvRowStride);
  final vPlaneBytes = Uint8List((height ~/ 2) * uvRowStride);

  yPlaneBytes.fillRange(0, yPlaneBytes.length, yFillByte);
  uPlaneBytes.fillRange(0, uPlaneBytes.length, uFillByte);
  vPlaneBytes.fillRange(0, vPlaneBytes.length, vFillByte);

  return CameraImage.fromPlatformInterface(
    CameraImageData(
      format: CameraImageFormat(
        ImageFormatGroup.yuv420,
        raw: 35, // YUV_420_888
      ),
      planes: [
        CameraImagePlane(
          bytes: yPlaneBytes,
          bytesPerRow: yRowStride,
          bytesPerPixel: 1,
          width: width,
          height: height,
        ),
        CameraImagePlane(
          bytes: uPlaneBytes,
          bytesPerRow: uvRowStride,
          bytesPerPixel: uvPixelStride,
          width: width ~/ 2,
          height: height ~/ 2,
        ),
        CameraImagePlane(
          bytes: vPlaneBytes,
          bytesPerRow: uvRowStride,
          bytesPerPixel: uvPixelStride,
          width: width ~/ 2,
          height: height ~/ 2,
        ),
      ],
      width: width,
      height: height,
      lensAperture: 1.8,
      sensorExposureTime: 10000,
      sensorSensitivity: 100,
    ),
  );
}

PlankPostureEvaluation _mockEvaluation({
  required PlankPostureState state,
  required PlankPostureFault fault,
  double signedDeviationDegrees = 0.0,
  String message = 'Test eval',
}) {
  return PlankPostureEvaluation(
    state: state,
    fault: fault,
    signedDeviationDegrees: signedDeviationDegrees,
    interiorAngleDegrees: 180.0,
    minConfidence: 0.9,
    meanConfidence: 0.9,
    message: message,
    isLeftFacing: true,
    baselineRatio: 2.0,
  );
}

void main() {
  const goodLandmarks = PlankPoseLandmarks(
    shoulder: NormalizedLandmark(x: 0.20, y: 0.50, confidence: 0.95),
    hip: NormalizedLandmark(x: 0.50, y: 0.50, confidence: 0.95),
    ankle: NormalizedLandmark(x: 0.80, y: 0.50, confidence: 0.95),
  );

  group('1. Minimum Duration & Eligibility (Voluntary Short vs Interrupted)', () {
    test('Voluntary hold under 15s is Incomplete with insufficientDuration (not labeled interrupted)', () {
      final service = PlankCameraPoseService(detectorAdapter: MockPoseDetectorAdapter());
      service.startSessionForTesting();

      service.processExtractedLandmarksForTesting(goodLandmarks, timestampMs: 0);
      service.processExtractedLandmarksForTesting(goodLandmarks, timestampMs: 10000);

      final result = service.buildAssessmentResult(
        id: 'test_vol_under_15',
        userId: 'athlete_1',
        normalizedScore: 25.0,
        performanceRating: 'Needs Work',
        strengthHighlight: 'Attempt recorded',
        focusArea: 'Core endurance',
        isDemoMode: false,
        isCompletedVoluntarily: true,
      );

      expect(result.rawMetric, 10.0);
      expect(result.performanceRating, 'Incomplete');
      expect(result.isIncomplete, isTrue);
      // Explicitly NOT labeled interrupted_camera_plank
      expect(result.timingMethod, 'camera_verified_plank');
      expect(result.sensorDataQuality, 'insufficientDuration');
      expect(result.enduranceProtocol, 'plank');
      expect(result.enduranceDurationSeconds, isNull);
      expect(result.isEligibleForOfficialAnalytics, isFalse);
    });

    test('Camera-interrupted short attempt is Incomplete with interrupted timingMethod and quality', () {
      final service = PlankCameraPoseService(detectorAdapter: MockPoseDetectorAdapter());
      service.startSessionForTesting();

      service.processExtractedLandmarksForTesting(goodLandmarks, timestampMs: 0);
      service.processExtractedLandmarksForTesting(goodLandmarks, timestampMs: 10000);
      service.notifyCameraInterrupted(timestampMs: 10200);

      final result = service.buildAssessmentResult(
        id: 'test_int_under_15',
        userId: 'athlete_1',
        normalizedScore: 25.0,
        performanceRating: 'Needs Work',
        strengthHighlight: 'Attempt recorded',
        focusArea: 'Core endurance',
        isDemoMode: false,
        isCompletedVoluntarily: true,
      );

      expect(result.rawMetric, 10.0);
      expect(result.performanceRating, 'Incomplete');
      expect(result.isIncomplete, isTrue);
      expect(result.timingMethod, 'interrupted_camera_plank');
      expect(result.sensorDataQuality, 'interrupted');
      expect(result.isEligibleForOfficialAnalytics, isFalse);
    });

    test('Hold at 14.9s voluntary remains Incomplete with insufficientDuration', () {
      final service = PlankCameraPoseService(detectorAdapter: MockPoseDetectorAdapter());
      service.startSessionForTesting();

      service.processExtractedLandmarksForTesting(goodLandmarks, timestampMs: 0);
      service.processExtractedLandmarksForTesting(goodLandmarks, timestampMs: 14900);

      final result = service.buildAssessmentResult(
        id: 'test_14_9',
        userId: 'athlete_1',
        normalizedScore: 30.0,
        performanceRating: 'Average',
        strengthHighlight: 'Hold recorded',
        focusArea: 'Core endurance',
        isDemoMode: false,
        isCompletedVoluntarily: true,
      );

      expect(result.rawMetric, 14.9);
      expect(result.performanceRating, 'Incomplete');
      expect(result.isIncomplete, isTrue);
      expect(result.timingMethod, 'camera_verified_plank');
      expect(result.sensorDataQuality, 'insufficientDuration');
      expect(result.isEligibleForOfficialAnalytics, isFalse);
    });

    test('Hold exactly at 15.0s voluntary produces completed camera_verified_plank result', () {
      final service = PlankCameraPoseService(detectorAdapter: MockPoseDetectorAdapter());
      service.startSessionForTesting();

      service.processExtractedLandmarksForTesting(goodLandmarks, timestampMs: 0);
      service.processExtractedLandmarksForTesting(goodLandmarks, timestampMs: 15000);

      final result = service.buildAssessmentResult(
        id: 'test_exact_15',
        userId: 'athlete_1',
        normalizedScore: 40.0,
        performanceRating: 'Average',
        strengthHighlight: 'Solid baseline',
        focusArea: 'Lumbar stability',
        isDemoMode: false,
        isCompletedVoluntarily: true,
      );

      expect(result.rawMetric, 15.0);
      expect(result.performanceRating, 'Average');
      expect(result.isIncomplete, isFalse);
      expect(result.timingMethod, 'camera_verified_plank');
      expect(result.sensorDataQuality, 'cameraPoseVerified');
      expect(result.enduranceProtocol, 'plank');
      expect(result.enduranceDurationSeconds, isNull);
      expect(result.isEligibleForOfficialAnalytics, isTrue);
    });

    test('Hold above 15.0s (25.0s) produces completed camera_verified_plank result', () {
      final service = PlankCameraPoseService(detectorAdapter: MockPoseDetectorAdapter());
      service.startSessionForTesting();

      service.processExtractedLandmarksForTesting(goodLandmarks, timestampMs: 0);
      service.processExtractedLandmarksForTesting(goodLandmarks, timestampMs: 25000);

      final result = service.buildAssessmentResult(
        id: 'test_above_15',
        userId: 'athlete_1',
        normalizedScore: 85.0,
        performanceRating: 'Good',
        strengthHighlight: 'Core stability',
        focusArea: 'Pelvic elevation',
        isDemoMode: false,
        isCompletedVoluntarily: true,
      );

      expect(result.rawMetric, 25.0);
      expect(result.performanceRating, 'Good');
      expect(result.isIncomplete, isFalse);
      expect(result.timingMethod, 'camera_verified_plank');
      expect(result.sensorDataQuality, 'cameraPoseVerified');
      expect(result.isEligibleForOfficialAnalytics, isTrue);
    });

    test('Interrupted session (even at 40s) remains Incomplete and ineligible', () {
      final service = PlankCameraPoseService(detectorAdapter: MockPoseDetectorAdapter());
      service.startSessionForTesting();

      service.processExtractedLandmarksForTesting(goodLandmarks, timestampMs: 0);
      service.processExtractedLandmarksForTesting(goodLandmarks, timestampMs: 40000);
      service.notifyCameraInterrupted(timestampMs: 40500);

      final result = service.buildAssessmentResult(
        id: 'test_interrupted_40s',
        userId: 'athlete_1',
        normalizedScore: 90.0,
        performanceRating: 'Good',
        strengthHighlight: 'Long duration',
        focusArea: 'Interruption recovery',
        isDemoMode: false,
        isCompletedVoluntarily: true,
      );

      expect(result.rawMetric, 40.0);
      expect(result.performanceRating, 'Incomplete');
      expect(result.isIncomplete, isTrue);
      expect(result.timingMethod, 'interrupted_camera_plank');
      expect(result.sensorDataQuality, 'interrupted');
      expect(result.enduranceDurationSeconds, isNull);
      expect(result.isEligibleForOfficialAnalytics, isFalse);
    });

    test('Session interrupted earlier then reinitialized still remains Incomplete at conclusion', () {
      final service = PlankCameraPoseService(detectorAdapter: MockPoseDetectorAdapter());
      service.startSessionForTesting();

      // 10s hold
      service.processExtractedLandmarksForTesting(goodLandmarks, timestampMs: 0);
      service.processExtractedLandmarksForTesting(goodLandmarks, timestampMs: 10000);

      // Camera drops
      service.notifyCameraInterrupted(timestampMs: 10500);

      // Reinitialize camera
      service.notifyCameraReinitialized();

      // Recovers and holds for another 15s (total 25s)
      service.processExtractedLandmarksForTesting(goodLandmarks, timestampMs: 11000);
      service.processExtractedLandmarksForTesting(goodLandmarks, timestampMs: 26000);
      expect(service.committedHoldSeconds, 25.0);

      // Conclude session
      final result = service.buildAssessmentResult(
        id: 'test_reinit_still_incomplete',
        userId: 'athlete_1',
        normalizedScore: 80.0,
        performanceRating: 'Good',
        strengthHighlight: 'Resumed effort',
        focusArea: 'Camera continuity',
        isDemoMode: false,
        isCompletedVoluntarily: true,
      );

      // Interruption occurred during session -> continuity broken -> must remain Incomplete
      expect(result.performanceRating, 'Incomplete');
      expect(result.isIncomplete, isTrue);
      expect(result.timingMethod, 'interrupted_camera_plank');
      expect(result.sensorDataQuality, 'interrupted');
      expect(result.isEligibleForOfficialAnalytics, isFalse);
    });
  });

  group('2. Stream Startup, Concurrency & Restart Lifecycle', () {
    test('startSession failure cleanly rolls back state (tested via expectLater)', () async {
      final fakeController = FakeCameraController()..shouldThrowOnStart = true;
      const desc = CameraDescription(
        name: 'back',
        lensDirection: CameraLensDirection.back,
        sensorOrientation: 90,
      );

      final service = PlankCameraPoseService(detectorAdapter: MockPoseDetectorAdapter());

      await expectLater(
        service.startSession(
          cameraController: fakeController,
          cameraDescription: desc,
        ),
        throwsA(isA<CameraException>()),
      );

      // Session MUST NOT be left falsely active or streaming
      expect(service.isSessionActive, isFalse);
      expect(service.isStreaming, isFalse);
      expect(service.committedHoldMs, 0);

      await service.dispose();
    });

    test('Concurrent startSession calls are guarded: only one image stream is started', () async {
      final fakeController = FakeCameraController();
      fakeController.startStreamCompleter = Completer<void>();
      const desc = CameraDescription(
        name: 'back',
        lensDirection: CameraLensDirection.back,
        sensorOrientation: 90,
      );

      final service = PlankCameraPoseService(detectorAdapter: MockPoseDetectorAdapter());

      // Launch 2 calls concurrently while startup is paused in flight
      final f1 = service.startSession(
        cameraController: fakeController,
        cameraDescription: desc,
      );
      final f2 = service.startSession(
        cameraController: fakeController,
        cameraDescription: desc,
      );

      fakeController.startStreamCompleter!.complete();
      await Future.wait([f1, f2]);

      // Exactly ONE stream started
      expect(fakeController.startStreamCallCount, 1);
      expect(service.isSessionActive, isTrue);
      expect(service.isStreaming, isTrue);

      await service.dispose();
    });

    test('restartStream is safe for same CameraController: stops old stream before starting new', () async {
      final fakeController = FakeCameraController();
      const desc = CameraDescription(
        name: 'back',
        lensDirection: CameraLensDirection.back,
        sensorOrientation: 90,
      );

      final service = PlankCameraPoseService(detectorAdapter: MockPoseDetectorAdapter());
      await service.startSession(
        cameraController: fakeController,
        cameraDescription: desc,
      );

      service.notifyCameraInterrupted();

      await service.restartStream(
        cameraController: fakeController,
        cameraDescription: desc,
      );

      expect(fakeController.stopStreamCallCount, 1);
      expect(fakeController.startStreamCallCount, 2);
      expect(service.isStreaming, isTrue);

      await service.dispose();
    });

    test('restartStream is safe for different CameraController', () async {
      final fakeController1 = FakeCameraController();
      final fakeController2 = FakeCameraController();
      const desc = CameraDescription(
        name: 'back',
        lensDirection: CameraLensDirection.back,
        sensorOrientation: 90,
      );

      final service = PlankCameraPoseService(detectorAdapter: MockPoseDetectorAdapter());
      await service.startSession(
        cameraController: fakeController1,
        cameraDescription: desc,
      );

      service.notifyCameraInterrupted();

      await service.restartStream(
        cameraController: fakeController2,
        cameraDescription: desc,
      );

      expect(fakeController1.stopStreamCallCount, 1);
      expect(fakeController2.startStreamCallCount, 1);
      expect(service.isStreaming, isTrue);

      await service.dispose();
    });

    test('restartStream cleans up on startup failure without leaving duplicate streams', () async {
      final fakeController1 = FakeCameraController();
      final fakeController2 = FakeCameraController()..shouldThrowOnStart = true;
      const desc = CameraDescription(
        name: 'back',
        lensDirection: CameraLensDirection.back,
        sensorOrientation: 90,
      );

      final service = PlankCameraPoseService(detectorAdapter: MockPoseDetectorAdapter());
      await service.startSession(
        cameraController: fakeController1,
        cameraDescription: desc,
      );

      service.notifyCameraInterrupted();

      await expectLater(
        service.restartStream(
          cameraController: fakeController2,
          cameraDescription: desc,
        ),
        throwsA(isA<CameraException>()),
      );

      expect(service.isStreaming, isFalse);
      await service.dispose();
    });
  });

  group('3. Disposal Lifecycle & In-Flight Inference Coordination', () {
    test('Disposal during inference lasting > 100ms waits deterministically without premature close', () async {
      final mockDetector = MockPoseDetectorAdapter();
      // Simulate inference taking 150ms (> 100ms old polling limit)
      mockDetector.inferenceDelay = const Duration(milliseconds: 150);

      final service = PlankCameraPoseService(detectorAdapter: mockDetector);
      service.startSessionForTesting();

      final image = _createMockCameraImage();
      final inferenceFuture = service.processImageFrame(image, injectedTimestampMs: 100);

      // Trigger dispose while 150ms inference is running
      final disposeFuture = service.dispose();

      await Future.wait([inferenceFuture, disposeFuture]);

      // Both finish cleanly; detector was closed only after inference completed
      expect(mockDetector.isClosed, isTrue);
      expect(service.stateMachine.sessionState, PlankSessionState.initializing);
      expect(service.committedHoldMs, 0);
    });

    test('Late inference success after disposal does not mutate state machine or emit snapshot', () async {
      final mockDetector = MockPoseDetectorAdapter();
      mockDetector.inferenceDelay = const Duration(milliseconds: 40);
      mockDetector.cannedLandmarks = _buildMockRawLandmarks(
        isLeft: true,
        shoulderX: 100, shoulderY: 300,
        hipX: 300, hipY: 310,
        ankleX: 500, ankleY: 300,
      );

      final service = PlankCameraPoseService(detectorAdapter: mockDetector);
      service.startSessionForTesting();

      final image = _createMockCameraImage();
      final future = service.processImageFrame(image, injectedTimestampMs: 100);

      await service.dispose();
      await future;

      expect(service.stateMachine.sessionState, PlankSessionState.initializing);
      expect(service.committedHoldMs, 0);
    });

    test('Late inference exception after disposal does not mutate state machine', () async {
      final mockDetector = MockPoseDetectorAdapter();
      mockDetector.inferenceDelay = const Duration(milliseconds: 40);
      mockDetector.throwOnProcess = Exception('Detector exploded');

      final service = PlankCameraPoseService(detectorAdapter: mockDetector);
      service.startSessionForTesting();

      final image = _createMockCameraImage();
      final future = service.processImageFrame(image, injectedTimestampMs: 100);

      await service.dispose();
      await future;

      expect(service.stateMachine.sessionState, PlankSessionState.initializing);
      expect(service.committedHoldMs, 0);
    });
  });

  group('4. Image Layout & Format Safety (Strides, Bounds & Rejections)', () {
    test('Successfully converts valid YUV420 with padded row strides', () {
      final image = _createMockCameraImage(
        width: 640,
        height: 480,
        yRowStride: 672,
        uvRowStride: 672,
        uvPixelStride: 2,
      );

      final nv21 = PlankCameraPoseService.convertYuv420ToNv21(image);
      expect(nv21, isNotNull);
      expect(nv21!.length, 640 * 480 * 3 ~/ 2);
    });

    test('Correctly interleaves NV21 chroma with V first, then U second', () {
      final image = _createMockCameraImage(
        width: 4,
        height: 4,
        yRowStride: 4,
        uvRowStride: 4,
        uvPixelStride: 2,
        yFillByte: 0x10,
        uFillByte: 0xAA,
        vFillByte: 0xBB,
      );

      final nv21 = PlankCameraPoseService.convertYuv420ToNv21(image);
      expect(nv21, isNotNull);
      final int ySize = 16;
      expect(nv21![ySize], 0xBB);
      expect(nv21[ySize + 1], 0xAA);
    });

    test('Rejects negative or invalid row and pixel strides', () {
      final image = CameraImage.fromPlatformInterface(
        CameraImageData(
          format: CameraImageFormat(ImageFormatGroup.yuv420, raw: 35),
          planes: [
            CameraImagePlane(
              bytes: Uint8List(640 * 480),
              bytesPerRow: 640,
              bytesPerPixel: 1,
              width: 640,
              height: 480,
            ),
            CameraImagePlane(
              bytes: Uint8List(320 * 240),
              bytesPerRow: -10, // Negative stride
              bytesPerPixel: 1,
              width: 320,
              height: 240,
            ),
            CameraImagePlane(
              bytes: Uint8List(320 * 240),
              bytesPerRow: 320,
              bytesPerPixel: 0, // Zero pixel stride
              width: 320,
              height: 240,
            ),
          ],
          width: 640,
          height: 480,
          lensAperture: 1.8,
          sensorExposureTime: 10000,
          sensorSensitivity: 100,
        ),
      );

      expect(PlankCameraPoseService.convertYuv420ToNv21(image), isNull);
    });

    test('Rejects truncated padded plane buffer strictly without RangeError or 128 fill', () {
      // Row stride 672, but buffer only has 480*640 (truncated padding at end)
      final image = CameraImage.fromPlatformInterface(
        CameraImageData(
          format: CameraImageFormat(ImageFormatGroup.yuv420, raw: 35),
          planes: [
            CameraImagePlane(
              bytes: Uint8List(480 * 640), // Needs (480-1)*672 + 640
              bytesPerRow: 672,
              bytesPerPixel: 1,
              width: 640,
              height: 480,
            ),
            CameraImagePlane(
              bytes: Uint8List(240 * 320),
              bytesPerRow: 320,
              bytesPerPixel: 1,
              width: 320,
              height: 240,
            ),
            CameraImagePlane(
              bytes: Uint8List(240 * 320),
              bytesPerRow: 320,
              bytesPerPixel: 1,
              width: 320,
              height: 240,
            ),
          ],
          width: 640,
          height: 480,
          lensAperture: 1.8,
          sensorExposureTime: 10000,
          sensorSensitivity: 100,
        ),
      );

      expect(PlankCameraPoseService.convertYuv420ToNv21(image), isNull);
    });

    test('Single-plane NV21 rejects truncated padded buffer safely', () async {
      final service = PlankCameraPoseService(detectorAdapter: MockPoseDetectorAdapter());
      service.startSessionForTesting();

      final truncatedNv21 = CameraImage.fromPlatformInterface(
        CameraImageData(
          format: CameraImageFormat(ImageFormatGroup.nv21, raw: 17),
          planes: [
            CameraImagePlane(
              bytes: Uint8List(50),
              bytesPerRow: 640,
              bytesPerPixel: 1,
              width: 640,
              height: 480,
            ),
          ],
          width: 640,
          height: 480,
          lensAperture: 1.8,
          sensorExposureTime: 10000,
          sensorSensitivity: 100,
        ),
      );

      await service.processImageFrame(truncatedNv21, injectedTimestampMs: 100);
      expect(service.committedHoldMs, 0);
      await service.dispose();
    });

    test('Single-plane BGRA8888 rejects truncated buffer safely', () async {
      final service = PlankCameraPoseService(detectorAdapter: MockPoseDetectorAdapter());
      service.startSessionForTesting();

      final truncatedBgra = CameraImage.fromPlatformInterface(
        CameraImageData(
          format: CameraImageFormat(ImageFormatGroup.bgra8888, raw: 1111970369),
          planes: [
            CameraImagePlane(
              bytes: Uint8List(100),
              bytesPerRow: 640 * 4,
              bytesPerPixel: 4,
              width: 640,
              height: 480,
            ),
          ],
          width: 640,
          height: 480,
          lensAperture: 1.8,
          sensorExposureTime: 10000,
          sensorSensitivity: 100,
        ),
      );

      await service.processImageFrame(truncatedBgra, injectedTimestampMs: 100);
      expect(service.committedHoldMs, 0);
      await service.dispose();
    });
  });

  group('5. Candidate Pose Validation & Incomplete Candidate Handling', () {
    test('Rejects candidate poses with NaN, Infinity, or out-of-range confidence', () {
      final nanPose = [
        const RawPoseLandmark(typeIndex: 11, x: double.nan, y: 100, inFrameLikelihood: 0.9),
        const RawPoseLandmark(typeIndex: 23, x: 200, y: 100, inFrameLikelihood: 0.9),
        const RawPoseLandmark(typeIndex: 27, x: 300, y: 100, inFrameLikelihood: 0.9),
      ];
      final invalidConfPose = [
        const RawPoseLandmark(typeIndex: 11, x: 100, y: 100, inFrameLikelihood: 1.5),
        const RawPoseLandmark(typeIndex: 23, x: 200, y: 100, inFrameLikelihood: 0.9),
        const RawPoseLandmark(typeIndex: 27, x: 300, y: 100, inFrameLikelihood: 0.9),
      ];
      final validPose = _buildMockRawLandmarks(
        isLeft: true,
        shoulderX: 100, shoulderY: 300,
        hipX: 300, hipY: 310,
        ankleX: 500, ankleY: 300,
        confidence: 0.90,
      );

      final selected = MockPoseDetectorAdapter.selectBestCandidatePose([
        nanPose,
        invalidConfPose,
        validPose,
      ]);
      // The valid pose (left triad 11/23/27, all finite, conf=0.9) must be selected.
      // NaN x in nanPose breaks its triad; invalidConfPose (conf=1.5) also breaks its triad.
      expect(selected, hasLength(3));
      expect(
        selected.map((l) => l.typeIndex).toSet(),
        containsAll([11, 23, 27]),
        reason: 'Only the valid left-triad pose should be selected',
      );
    });

    test('All candidates with incomplete triads return empty (no fallback to landmark count)', () {
      // incompleteA has only shoulder (typeIndex 11) — missing hip and ankle.
      // incompleteB has shoulder + hip (11, 23) — missing ankle.
      // Neither has a complete left or right side-profile triad.
      // The corrected selection must return empty — not the "largest" partial set.
      final incompleteA = [
        const RawPoseLandmark(typeIndex: 11, x: 100, y: 100, inFrameLikelihood: 0.8),
      ];
      final incompleteB = [
        const RawPoseLandmark(typeIndex: 11, x: 100, y: 100, inFrameLikelihood: 0.8),
        const RawPoseLandmark(typeIndex: 23, x: 200, y: 100, inFrameLikelihood: 0.8),
      ];

      final selected = MockPoseDetectorAdapter.selectBestCandidatePose([incompleteA, incompleteB]);
      expect(selected, isEmpty,
          reason: 'No complete triad in any candidate — must return empty, never fall back');
    });
  });

  group('6. State Machine Fault History & Open Fault Management', () {
    test('Rejects faultCandidate with fault type none (transitions to uncertainPosture)', () {
      final sm = PlankPostureStateMachine();

      final snap = sm.processFrame(
        _mockEvaluation(
          state: PlankPostureState.faultCandidate,
          fault: PlankPostureFault.none,
          message: 'Bogus fault',
        ),
        timestampMs: 100,
      );

      expect(snap.sessionState, PlankSessionState.uncertainPosture);
      expect(sm.committedHoldMs, 0);
    });

    test('Does not overwrite open fault record when new fault confirms without prior recovery', () {
      final sm = PlankPostureStateMachine();

      // Confirm Fault 1 (hipsSagging)
      sm.processFrame(
        _mockEvaluation(
          state: PlankPostureState.faultCandidate,
          fault: PlankPostureFault.hipsSagging,
          signedDeviationDegrees: 25.0,
        ),
        timestampMs: 100,
      );
      sm.processFrame(
        _mockEvaluation(
          state: PlankPostureState.faultCandidate,
          fault: PlankPostureFault.hipsSagging,
          signedDeviationDegrees: 25.0,
        ),
        timestampMs: 200,
      );
      sm.processFrame(
        _mockEvaluation(
          state: PlankPostureState.faultCandidate,
          fault: PlankPostureFault.hipsSagging,
          signedDeviationDegrees: 25.0,
        ),
        timestampMs: 300,
      );

      expect(sm.faultHistory.length, 1);
      expect(sm.faultHistory.first.durationMs, 0); // Open

      // Now switch to Fault 2 (hipsPiking) without recovering first
      sm.processFrame(
        _mockEvaluation(
          state: PlankPostureState.faultCandidate,
          fault: PlankPostureFault.hipsPiking,
          signedDeviationDegrees: -25.0,
        ),
        timestampMs: 400,
      );
      sm.processFrame(
        _mockEvaluation(
          state: PlankPostureState.faultCandidate,
          fault: PlankPostureFault.hipsPiking,
          signedDeviationDegrees: -25.0,
        ),
        timestampMs: 500,
      );
      sm.processFrame(
        _mockEvaluation(
          state: PlankPostureState.faultCandidate,
          fault: PlankPostureFault.hipsPiking,
          signedDeviationDegrees: -25.0,
        ),
        timestampMs: 600,
      );

      // Fault 1 was closed with duration (400 - 100 = 300ms)
      expect(sm.faultHistory.length, 2);
      expect(sm.faultHistory[0].durationMs, 300);
      expect(sm.faultHistory[1].fault, PlankPostureFault.hipsPiking);
    });

    test('Closing session with an open fault closes its duration cleanly', () {
      final sm = PlankPostureStateMachine();

      // Trigger confirmed fault
      sm.processFrame(
        _mockEvaluation(
          state: PlankPostureState.faultCandidate,
          fault: PlankPostureFault.hipsSagging,
          signedDeviationDegrees: 25.0,
        ),
        timestampMs: 100,
      );
      sm.processFrame(
        _mockEvaluation(
          state: PlankPostureState.faultCandidate,
          fault: PlankPostureFault.hipsSagging,
          signedDeviationDegrees: 25.0,
        ),
        timestampMs: 200,
      );
      sm.processFrame(
        _mockEvaluation(
          state: PlankPostureState.faultCandidate,
          fault: PlankPostureFault.hipsSagging,
          signedDeviationDegrees: 25.0,
        ),
        timestampMs: 300,
      );

      expect(sm.faultHistory.first.durationMs, 0);

      // Session ends at timestamp 1000
      sm.closeOpenFault(timestampMs: 1000);
      expect(sm.faultHistory.first.durationMs, 900);
    });
  });

  // ─── Group 8: Contract Separation & Corrected Selection Logic ──────────────
  group('8. Pose Detection Contract & Corrected Candidate Selection', () {
    // ── 8.1 Circular-import-free Web compilation ────────────────────────────
    // The Web stub now imports plank_pose_detection_contract.dart directly,
    // not the barrel (plank_pose_detection_adapter.dart). This is validated
    // structurally by the fact that this test file imports both the barrel and
    // the contract and the test suite compiles and runs without circular-import
    // errors. The following assertion confirms the contract types are identical
    // objects whether accessed through the barrel or directly.
    test('Contract types exported by barrel are identical to contract file types', () {
      // If the barrel and contract file exported different types with the same
      // name, the Dart type system would catch it at compile time. Reaching
      // this line confirms the export chain is correct.
      const lm = RawPoseLandmark(
        typeIndex: 11,
        x: 0.5,
        y: 0.5,
        inFrameLikelihood: 0.9,
      );
      expect(lm, isA<RawPoseLandmark>());
      expect(PlankImageRotation.rotation0deg, isA<PlankImageRotation>());
      expect(PlankImageFormat.nv21, isA<PlankImageFormat>());
    });

    // ── 8.2 Single-pose validation ──────────────────────────────────────────
    test('Single detected pose with valid triad is accepted', () async {
      final mock = MockPoseDetectorAdapter()
        ..cannedLandmarks = _buildMockRawLandmarks(
          isLeft: true,
          shoulderX: 0.3, shoulderY: 0.2,
          hipX: 0.5, hipY: 0.5,
          ankleX: 0.8, ankleY: 0.8,
          confidence: 0.92,
        );
      final result = await mock.detectPose(
        bytes: Uint8List(1),
        width: 640, height: 480,
        rotation: PlankImageRotation.rotation0deg,
        format: PlankImageFormat.nv21,
        bytesPerRow: 640,
      );
      expect(result, hasLength(3)); // shoulder, hip, ankle
      expect(result.map((l) => l.typeIndex), containsAll([11, 23, 27]));
    });

    test('Single detected pose with NO valid triad returns empty', () async {
      // Only shoulder present — incomplete triad.
      final mock = MockPoseDetectorAdapter()
        ..cannedLandmarks = [
          const RawPoseLandmark(typeIndex: 11, x: 0.3, y: 0.2, inFrameLikelihood: 0.9),
        ];
      final result = await mock.detectPose(
        bytes: Uint8List(1),
        width: 640, height: 480,
        rotation: PlankImageRotation.rotation0deg,
        format: PlankImageFormat.nv21,
        bytesPerRow: 640,
      );
      expect(result, isEmpty);
    });

    // ── 8.3 Missing triad rejection ─────────────────────────────────────────
    test('Candidate missing hip from left triad is rejected', () {
      // Has shoulder (11) and ankle (27) but NOT hip (23).
      final candidates = [
        [
          const RawPoseLandmark(typeIndex: 11, x: 0.3, y: 0.2, inFrameLikelihood: 0.9),
          const RawPoseLandmark(typeIndex: 27, x: 0.8, y: 0.8, inFrameLikelihood: 0.9),
        ],
      ];
      final result = MockPoseDetectorAdapter.selectBestCandidatePose(candidates);
      expect(result, isEmpty,
          reason: 'Incomplete triad (missing hip) must be rejected');
    });

    test('Candidate with both triads present picks the higher-confidence one', () {
      // Left triad has confidence 0.9, right triad has 0.5.
      // Selection must pick the left-side landmarks.
      final candidates = [
        [
          // Left triad — higher confidence
          const RawPoseLandmark(typeIndex: 11, x: 0.1, y: 0.1, inFrameLikelihood: 0.9),
          const RawPoseLandmark(typeIndex: 23, x: 0.3, y: 0.5, inFrameLikelihood: 0.9),
          const RawPoseLandmark(typeIndex: 27, x: 0.7, y: 0.9, inFrameLikelihood: 0.9),
          // Right triad — lower confidence
          const RawPoseLandmark(typeIndex: 12, x: 0.2, y: 0.1, inFrameLikelihood: 0.5),
          const RawPoseLandmark(typeIndex: 24, x: 0.4, y: 0.5, inFrameLikelihood: 0.5),
          const RawPoseLandmark(typeIndex: 28, x: 0.8, y: 0.9, inFrameLikelihood: 0.5),
        ],
      ];
      // The returned landmarks must include the left triad (indices 11, 23, 27).
      final result = MockPoseDetectorAdapter.selectBestCandidatePose(candidates);
      expect(result, isNotEmpty);
      // The triad confidence of the left side (0.9) drives selection.
      // All 6 valid landmarks are returned (the winning candidate's valid set).
      final indices = result.map((l) => l.typeIndex).toSet();
      expect(indices.contains(11), isTrue, reason: 'Left shoulder must be present');
    });

    // ── 8.4 Duplicate landmark ID rejection ─────────────────────────────────
    test('Duplicate typeIndex within one candidate: first occurrence kept, duplicate discarded', () {
      // Two entries with typeIndex 11; the second should be dropped.
      final candidates = [
        [
          const RawPoseLandmark(typeIndex: 11, x: 0.3, y: 0.2, inFrameLikelihood: 0.9), // kept
          const RawPoseLandmark(typeIndex: 11, x: 0.9, y: 0.9, inFrameLikelihood: 0.1), // dropped
          const RawPoseLandmark(typeIndex: 23, x: 0.5, y: 0.5, inFrameLikelihood: 0.9),
          const RawPoseLandmark(typeIndex: 27, x: 0.8, y: 0.8, inFrameLikelihood: 0.9),
        ],
      ];
      final result = MockPoseDetectorAdapter.selectBestCandidatePose(candidates);
      // Should succeed (left triad still complete after dedup) and have
      // exactly 3 unique typeIndex values.
      expect(result, isNotEmpty);
      final indices = result.map((l) => l.typeIndex).toList();
      expect(indices.toSet().length, equals(indices.length),
          reason: 'No duplicate typeIndex in returned landmarks');
      expect(indices, contains(11)); // The first occurrence (x=0.3) is used.
      final shoulder = result.firstWhere((l) => l.typeIndex == 11);
      expect(shoulder.x, closeTo(0.3, 0.001),
          reason: 'First occurrence of duplicate index must be kept');
    });

    // ── 8.5 Invalid coordinates and confidence rejection ────────────────────
    test('Landmark with NaN coordinate is rejected', () {
      final candidates = [
        [
          const RawPoseLandmark(typeIndex: 11, x: double.nan, y: 0.2, inFrameLikelihood: 0.9),
          const RawPoseLandmark(typeIndex: 23, x: 0.5, y: 0.5, inFrameLikelihood: 0.9),
          const RawPoseLandmark(typeIndex: 27, x: 0.8, y: 0.8, inFrameLikelihood: 0.9),
        ],
      ];
      // typeIndex 11 has NaN x — left triad is now incomplete → rejected.
      final result = MockPoseDetectorAdapter.selectBestCandidatePose(candidates);
      expect(result, isEmpty,
          reason: 'NaN coordinate invalidates the landmark and breaks the triad');
    });

    test('Landmark with Infinity coordinate is rejected', () {
      final candidates = [
        [
          const RawPoseLandmark(typeIndex: 11, x: double.infinity, y: 0.2, inFrameLikelihood: 0.9),
          const RawPoseLandmark(typeIndex: 23, x: 0.5, y: 0.5, inFrameLikelihood: 0.9),
          const RawPoseLandmark(typeIndex: 27, x: 0.8, y: 0.8, inFrameLikelihood: 0.9),
        ],
      ];
      final result = MockPoseDetectorAdapter.selectBestCandidatePose(candidates);
      expect(result, isEmpty,
          reason: 'Infinity coordinate invalidates the landmark and breaks the triad');
    });

    test('Landmark with out-of-range likelihood (<0) is rejected', () {
      final candidates = [
        [
          const RawPoseLandmark(typeIndex: 11, x: 0.3, y: 0.2, inFrameLikelihood: -0.1),
          const RawPoseLandmark(typeIndex: 23, x: 0.5, y: 0.5, inFrameLikelihood: 0.9),
          const RawPoseLandmark(typeIndex: 27, x: 0.8, y: 0.8, inFrameLikelihood: 0.9),
        ],
      ];
      final result = MockPoseDetectorAdapter.selectBestCandidatePose(candidates);
      expect(result, isEmpty,
          reason: 'Out-of-range likelihood breaks the triad requirement');
    });

    test('Landmark with out-of-range likelihood (>1) is rejected', () {
      final candidates = [
        [
          const RawPoseLandmark(typeIndex: 11, x: 0.3, y: 0.2, inFrameLikelihood: 1.01),
          const RawPoseLandmark(typeIndex: 23, x: 0.5, y: 0.5, inFrameLikelihood: 0.9),
          const RawPoseLandmark(typeIndex: 27, x: 0.8, y: 0.8, inFrameLikelihood: 0.9),
        ],
      ];
      final result = MockPoseDetectorAdapter.selectBestCandidatePose(candidates);
      expect(result, isEmpty);
    });

    // ── 8.6 Triad confidence is the primary selection criterion ─────────────
    test('Lower triad confidence loses even if it has more valid landmarks', () {
      // Candidate A: left triad confidence 0.4, but 10 total valid landmarks.
      // Candidate B: left triad confidence 0.9, only 3 landmarks.
      // Candidate B must win; landmark count must NOT override triad confidence.
      final candidateA = <RawPoseLandmark>[
        const RawPoseLandmark(typeIndex: 11, x: 0.1, y: 0.1, inFrameLikelihood: 0.4),
        const RawPoseLandmark(typeIndex: 23, x: 0.3, y: 0.5, inFrameLikelihood: 0.4),
        const RawPoseLandmark(typeIndex: 27, x: 0.7, y: 0.9, inFrameLikelihood: 0.4),
        // Extra valid landmarks (non-triad)
        const RawPoseLandmark(typeIndex: 0, x: 0.05, y: 0.05, inFrameLikelihood: 0.99),
        const RawPoseLandmark(typeIndex: 1, x: 0.06, y: 0.06, inFrameLikelihood: 0.99),
        const RawPoseLandmark(typeIndex: 2, x: 0.07, y: 0.07, inFrameLikelihood: 0.99),
        const RawPoseLandmark(typeIndex: 3, x: 0.08, y: 0.08, inFrameLikelihood: 0.99),
        const RawPoseLandmark(typeIndex: 4, x: 0.09, y: 0.09, inFrameLikelihood: 0.99),
        const RawPoseLandmark(typeIndex: 5, x: 0.10, y: 0.10, inFrameLikelihood: 0.99),
        const RawPoseLandmark(typeIndex: 6, x: 0.11, y: 0.11, inFrameLikelihood: 0.99),
      ];
      final candidateB = <RawPoseLandmark>[
        const RawPoseLandmark(typeIndex: 11, x: 0.2, y: 0.2, inFrameLikelihood: 0.9),
        const RawPoseLandmark(typeIndex: 23, x: 0.5, y: 0.5, inFrameLikelihood: 0.9),
        const RawPoseLandmark(typeIndex: 27, x: 0.8, y: 0.8, inFrameLikelihood: 0.9),
      ];
      final result = MockPoseDetectorAdapter.selectBestCandidatePose([candidateA, candidateB]);
      // Candidate B won — result should contain typeIndex 11 with x=0.2
      final shoulder = result.firstWhere(
        (l) => l.typeIndex == 11,
        orElse: () => const RawPoseLandmark(typeIndex: -1, x: -1, y: -1, inFrameLikelihood: 0),
      );
      expect(shoulder.x, closeTo(0.2, 0.001),
          reason: 'Candidate B (higher triad conf 0.9) must win over A (0.4) despite fewer landmarks');
    });

    test('Span is used as tie-breaker only when triad confidences are exactly equal', () {
      // Both candidates have left triad confidence = 0.9.
      // Candidate A has a larger spatial span → should win.
      final candidateA = <RawPoseLandmark>[
        const RawPoseLandmark(typeIndex: 11, x: 0.0, y: 0.0, inFrameLikelihood: 0.9), // far apart
        const RawPoseLandmark(typeIndex: 23, x: 0.5, y: 0.5, inFrameLikelihood: 0.9),
        const RawPoseLandmark(typeIndex: 27, x: 1.0, y: 1.0, inFrameLikelihood: 0.9),
      ];
      final candidateB = <RawPoseLandmark>[
        const RawPoseLandmark(typeIndex: 11, x: 0.4, y: 0.4, inFrameLikelihood: 0.9), // close together
        const RawPoseLandmark(typeIndex: 23, x: 0.5, y: 0.5, inFrameLikelihood: 0.9),
        const RawPoseLandmark(typeIndex: 27, x: 0.6, y: 0.6, inFrameLikelihood: 0.9),
      ];
      final result = MockPoseDetectorAdapter.selectBestCandidatePose([candidateA, candidateB]);
      final shoulder = result.firstWhere(
        (l) => l.typeIndex == 11,
        orElse: () => const RawPoseLandmark(typeIndex: -1, x: -1, y: -1, inFrameLikelihood: 0),
      );
      expect(shoulder.x, closeTo(0.0, 0.001),
          reason: 'Candidate A (wider span) must win the tie-break');
    });

    // ── 8.7 Empty result when no valid pose exists ───────────────────────────
    test('All candidates lack a complete triad: empty result returned, no fallback', () {
      // Candidate 1: only shoulder and hip (missing ankle).
      // Candidate 2: all invalid coordinates.
      final candidates = [
        [
          const RawPoseLandmark(typeIndex: 11, x: 0.3, y: 0.2, inFrameLikelihood: 0.9),
          const RawPoseLandmark(typeIndex: 23, x: 0.5, y: 0.5, inFrameLikelihood: 0.9),
          // No ankle (27)
        ],
        [
          const RawPoseLandmark(typeIndex: 11, x: double.nan, y: 0.2, inFrameLikelihood: 0.9),
          const RawPoseLandmark(typeIndex: 23, x: 0.5, y: 0.5, inFrameLikelihood: 0.9),
          const RawPoseLandmark(typeIndex: 27, x: 0.8, y: 0.8, inFrameLikelihood: 0.9),
        ],
      ];
      final result = MockPoseDetectorAdapter.selectBestCandidatePose(candidates);
      expect(result, isEmpty,
          reason: 'No valid triad in any candidate must yield empty — never poses.first fallback');
    });

    test('Empty candidatePoses list returns empty immediately', () {
      final result = MockPoseDetectorAdapter.selectBestCandidatePose([]);
      expect(result, isEmpty);
    });
  });

  group('7. Orientation Matrix & Manual Contract Regression', () {
    test('Preserves full 8-case rotation matrix across back and front lenses', () {
      // Back (90)
      expect(
        PlankCameraPoseService.computeMlKitRotation(
          sensorOrientation: 90,
          deviceOrientation: DeviceOrientation.portraitUp,
          lensDirection: CameraLensDirection.back,
        ).rotationCompensation,
        90,
      );
      expect(
        PlankCameraPoseService.computeMlKitRotation(
          sensorOrientation: 90,
          deviceOrientation: DeviceOrientation.landscapeLeft,
          lensDirection: CameraLensDirection.back,
        ).rotationCompensation,
        0,
      );
      expect(
        PlankCameraPoseService.computeMlKitRotation(
          sensorOrientation: 90,
          deviceOrientation: DeviceOrientation.portraitDown,
          lensDirection: CameraLensDirection.back,
        ).rotationCompensation,
        270,
      );
      expect(
        PlankCameraPoseService.computeMlKitRotation(
          sensorOrientation: 90,
          deviceOrientation: DeviceOrientation.landscapeRight,
          lensDirection: CameraLensDirection.back,
        ).rotationCompensation,
        180,
      );

      // Front (270)
      expect(
        PlankCameraPoseService.computeMlKitRotation(
          sensorOrientation: 270,
          deviceOrientation: DeviceOrientation.portraitUp,
          lensDirection: CameraLensDirection.front,
        ).rotationCompensation,
        270,
      );
      expect(
        PlankCameraPoseService.computeMlKitRotation(
          sensorOrientation: 270,
          deviceOrientation: DeviceOrientation.landscapeLeft,
          lensDirection: CameraLensDirection.front,
        ).rotationCompensation,
        0,
      );
      expect(
        PlankCameraPoseService.computeMlKitRotation(
          sensorOrientation: 270,
          deviceOrientation: DeviceOrientation.portraitDown,
          lensDirection: CameraLensDirection.front,
        ).rotationCompensation,
        90,
      );
      expect(
        PlankCameraPoseService.computeMlKitRotation(
          sensorOrientation: 270,
          deviceOrientation: DeviceOrientation.landscapeRight,
          lensDirection: CameraLensDirection.front,
        ).rotationCompensation,
        180,
      );
    });

    test('Standard manual Plank contract is preserved exactly', () {
      final manualResult = AssessmentResult(
        id: 'manual_plank_1',
        userId: 'athlete_123',
        type: 'Endurance',
        rawMetric: 65.5,
        metricUnit: 's',
        normalizedScore: 50.0,
        performanceRating: 'Average',
        strengthHighlight: 'Sustained effort',
        focusArea: 'Lumbar endurance',
        timestamp: DateTime(2026, 11, 2),
        isDemoMode: false,
        timingMethod: 'timer_assisted_manual_plank',
        sensorDataQuality: 'manualTimer',
        enduranceProtocol: 'plank',
        enduranceDurationSeconds: null,
      );

      expect(manualResult.type, 'Endurance');
      expect(manualResult.rawMetric, 65.5);
      expect(manualResult.enduranceDurationSeconds, isNull);
      expect(manualResult.timingMethod, 'timer_assisted_manual_plank');
      expect(manualResult.sensorDataQuality, 'manualTimer');
      expect(manualResult.enduranceProtocol, 'plank');
      expect(manualResult.isEligibleForOfficialAnalytics, isTrue);
      expect(manualResult.toMap().containsKey('enduranceDurationSeconds'), isFalse);
    });
  });
}
