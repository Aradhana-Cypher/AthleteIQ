import 'dart:async';
// ignore: unnecessary_import
import 'dart:typed_data';
import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import '../../models/assessment_result.dart';
import 'plank_pose_detection_adapter.dart';
import 'plank_posture_service.dart';
import 'plank_posture_state_machine.dart';

// ---------------------------------------------------------------------------
// Batch 3A-3: Plank Camera Stream & Pose Detection Orchestrator
//
// Lifecycle-safe service that manages:
//   • Camera preview & image stream listening (NV21 / BGRA8888)
//   • Monotonic frame timestamping via session Stopwatch
//   • Frame concurrency guard with guaranteed finally release
//   • Safe YUV-to-NV21 conversion with bounds and stride validation
//   • Dynamic side-profile triad selection (Left vs Right)
//   • Coordinate normalization boundary (rotation & mirror applied once)
//   • State-machine integration with backdated fault accounting
//   • Incomplete vs completed assessment result generation (>=15s threshold)
// ---------------------------------------------------------------------------

/// Mode of Plank assessment selected by the athlete.
enum PlankAssessmentMode {
  /// Standard manual timer without camera / pose monitoring.
  manualStopwatch,

  /// AI-assisted posture monitoring via on-device pose estimation.
  cameraVerified,
}

/// Core service coordinating camera frames, pose estimation, and posture state.
class PlankCameraPoseService {
  final PlankPoseDetectorAdapter _detectorAdapter;
  final PlankPostureStateMachine _stateMachine = PlankPostureStateMachine();

  // Monotonic session timer
  final Stopwatch _sessionStopwatch = Stopwatch();

  // Concurrency & lifecycle guards
  bool _isProcessingFrame = false;
  bool _isSessionActive = false;
  bool _isStartingSession = false;
  bool _isRestartingStream = false;
  bool _isStreaming = false;
  bool _isDisposed = false;
  bool _hasCameraInterrupted = false;

  // In-flight inference tracking for deterministic disposal
  Future<void>? _currentInferenceFuture;

  // Stream controller for live UI updates
  final StreamController<PlankSessionSnapshot> _snapshotController =
      StreamController<PlankSessionSnapshot>.broadcast();

  // Camera stream subscription and controller references
  CameraController? _cameraController;
  CameraDescription? _cameraDescription;
  DeviceOrientation? _currentDeviceOrientation;

  PlankCameraPoseService({
    PlankPoseDetectorAdapter? detectorAdapter,
  }) : _detectorAdapter = detectorAdapter ?? MlKitPoseDetectorAdapter();

  // ─── Public Getters ──────────────────────────────────────────────────────

  /// Broadcast stream of real-time session snapshots for UI rendering.
  Stream<PlankSessionSnapshot> get sessionStream => _snapshotController.stream;

  /// Underlying state machine instance.
  PlankPostureStateMachine get stateMachine => _stateMachine;

  /// Current official committed hold duration in milliseconds. Non-decreasing.
  int get committedHoldMs => _stateMachine.committedHoldMs;

  /// Current official committed hold duration in seconds.
  double get committedHoldSeconds => _stateMachine.committedHoldMs / 1000.0;

  /// Current confirmed fault log.
  List<PlankFaultRecord> get faultHistory => _stateMachine.faultHistory;

  /// Whether the session is currently active.
  bool get isSessionActive => _isSessionActive && !_isDisposed;

  /// Whether the camera image stream is currently running.
  bool get isStreaming => _isStreaming && !_isDisposed;

  /// Whether camera hardware interruption occurred at any point during this session.
  bool get hasCameraInterrupted =>
      _hasCameraInterrupted || _stateMachine.hasInterruptionOccurred;

  // ─── Orientation Control ─────────────────────────────────────────────────

  /// Updates the current device orientation from sensor or UI callbacks.
  void updateDeviceOrientation(DeviceOrientation orientation) {
    _currentDeviceOrientation = orientation;
  }

  // ─── Session Lifecycle ───────────────────────────────────────────────────

  /// Starts the camera posture assessment session.
  ///
  /// Initializes the session Stopwatch and begins receiving camera frames.
  /// Awaits stream initialization, prevents concurrent startup, and fails safely.
  Future<void> startSession({
    required CameraController cameraController,
    required CameraDescription cameraDescription,
  }) async {
    if (_isDisposed) return;
    if (_isSessionActive || _isStreaming || _isStartingSession) {
      // Prevent duplicate and concurrent stream starts
      return;
    }
    _isStartingSession = true;

    _cameraController = cameraController;
    _cameraDescription = cameraDescription;

    try {
      await _cameraController!.startImageStream((CameraImage image) {
        processImageFrame(image);
      });
      _isStreaming = true;
      _isSessionActive = true;
      _sessionStopwatch.reset();
      _sessionStopwatch.start();
    } catch (e) {
      // Cleanly roll back state on stream startup failure
      _isStreaming = false;
      _isSessionActive = false;
      _sessionStopwatch.stop();
      rethrow;
    } finally {
      _isStartingSession = false;
    }
  }

  /// Manually starts a session with an injected timestamp source (for tests).
  void startSessionForTesting({
    CameraDescription? cameraDescription,
    DeviceOrientation? deviceOrientation,
  }) {
    if (_isDisposed) return;
    _cameraDescription = cameraDescription;
    _currentDeviceOrientation = deviceOrientation;
    _isSessionActive = true;
    _isStreaming = true;
    _sessionStopwatch.reset();
    _sessionStopwatch.start();
  }

  /// Restarts the camera stream safely after an interruption.
  /// Safe for both the same and a different CameraController.
  Future<void> restartStream({
    required CameraController cameraController,
    required CameraDescription cameraDescription,
  }) async {
    if (_isDisposed) return;
    if (_isStartingSession || _isRestartingStream) return;
    _isRestartingStream = true;

    try {
      final oldController = _cameraController;
      if (oldController != null) {
        try {
          await oldController.stopImageStream();
        } catch (_) {}
      }
      if (cameraController != oldController) {
        try {
          await cameraController.stopImageStream();
        } catch (_) {}
      }
      _isStreaming = false;

      _cameraController = cameraController;
      _cameraDescription = cameraDescription;

      await _cameraController!.startImageStream((CameraImage image) {
        processImageFrame(image);
      });
      _isStreaming = true;
      _isSessionActive = true;
      notifyCameraReinitialized();
    } catch (e) {
      _isStreaming = false;
      rethrow;
    } finally {
      _isRestartingStream = false;
    }
  }

  /// Processes a single camera image buffer frame.
  ///
  /// Guarantees:
  ///   1. Dropped overlapping frames if inference is in-flight.
  ///   2. Monotonic timestamp sampled once at buffer arrival and reused everywhere.
  ///   3. Concurrency lock unconditionally released in finally.
  ///   4. Zero state-machine or UI updates if disposed during inference.
  Future<void> processImageFrame(
    CameraImage image, {
    int? injectedTimestampMs,
    DeviceOrientation? deviceOrientation,
  }) async {
    // Guard 1: Drop frame if busy, inactive, or disposed
    if (_isProcessingFrame || !_isSessionActive || _isDisposed) {
      return;
    }
    _isProcessingFrame = true;

    final completer = Completer<void>();
    _currentInferenceFuture = completer.future;

    // Guard 2: Sample monotonic timestamp ONCE at frame arrival
    final int frameTimestampMs =
        injectedTimestampMs ?? _sessionStopwatch.elapsedMilliseconds;

    try {
      final DeviceOrientation effectiveOrientation = deviceOrientation ??
          _currentDeviceOrientation ??
          _cameraController?.value.deviceOrientation ??
          DeviceOrientation.portraitUp;

      final int sensorOrientation = _cameraDescription?.sensorOrientation ?? 90;
      final bool isFrontCamera =
          _cameraDescription?.lensDirection == CameraLensDirection.front;

      final inputData = _extractInputData(
        image: image,
        sensorOrientation: sensorOrientation,
        deviceOrientation: effectiveOrientation,
        isFrontCamera: isFrontCamera,
      );

      if (inputData == null) {
        if (_isDisposed || !_isSessionActive) return;
        final snapshot = _stateMachine.processFrame(
          PlankPostureEvaluation.unusable(
            state: PlankPostureState.notInFrame,
            fault: PlankPostureFault.athleteNotInFrame,
            message: 'Unsupported camera image format or plane layout',
          ),
          timestampMs: frameTimestampMs,
        );
        _emitSnapshot(snapshot);
        return;
      }

      // Invoke pose detection adapter
      final List<RawPoseLandmark> landmarks = await _detectorAdapter.detectPose(
        bytes: inputData.bytes,
        width: inputData.width,
        height: inputData.height,
        rotation: inputData.rotation,
        format: inputData.format,
        bytesPerRow: inputData.bytesPerRow,
      );

      // Guard 3: Discard late result if session was closed or disposed during inference
      if (_isDisposed || !_isSessionActive) return;

      // Extract and evaluate side-profile landmarks
      final poseLandmarks = extractSideProfileLandmarks(
        landmarks: landmarks,
        rawWidth: inputData.width.toDouble(),
        rawHeight: inputData.height.toDouble(),
        rotationDegrees: inputData.rotationCompensation,
        isFrontCamera: isFrontCamera,
      );

      final evaluation = PlankPostureGeometryEngine.evaluate(poseLandmarks);

      // Guard 4: Final check before state-machine mutation
      if (_isDisposed || !_isSessionActive) return;

      final snapshot = _stateMachine.processFrame(
        evaluation,
        timestampMs: frameTimestampMs,
      );
      _emitSnapshot(snapshot);
    } catch (error) {
      // Guard 5: Safe handling of transient detector exception using identical timestamp
      if (_isDisposed || !_isSessionActive) return;

      final snapshot = _stateMachine.processFrame(
        PlankPostureEvaluation.unusable(
          state: PlankPostureState.notInFrame,
          fault: PlankPostureFault.athleteNotInFrame,
          message: 'Transient pose detector error: $error',
        ),
        timestampMs: frameTimestampMs,
      );
      _emitSnapshot(snapshot);
    } finally {
      _isProcessingFrame = false;
      if (!completer.isCompleted) completer.complete();
    }
  }

  /// Processes an already extracted landmark set directly (for mock and unit tests).
  void processExtractedLandmarksForTesting(
    PlankPoseLandmarks? landmarks, {
    required int timestampMs,
  }) {
    if (_isDisposed || !_isSessionActive) return;

    final evaluation = PlankPostureGeometryEngine.evaluate(landmarks);
    final snapshot = _stateMachine.processFrame(
      evaluation,
      timestampMs: timestampMs,
    );
    _emitSnapshot(snapshot);
  }

  // ─── Camera Interruption & Lifecycle Signals ─────────────────────────────

  /// Signals that the camera hardware stream was disrupted (backgrounded, incoming call, crash).
  void notifyCameraInterrupted({int? timestampMs}) {
    if (_isDisposed) return;
    _isStreaming = false;
    _hasCameraInterrupted = true;
    final int elapsed = _sessionStopwatch.elapsedMilliseconds;
    final int lastMs = _stateMachine.lastAcceptedTimestampMs ?? 0;
    final int ts = timestampMs ?? (elapsed > lastMs ? elapsed : lastMs + 1);
    final snapshot = _stateMachine.notifyCameraInterrupted(timestampMs: ts);
    _emitSnapshot(snapshot);
  }

  /// Handles camera stream errors separately from transient pose inference errors.
  void notifyCameraStreamError(Object error, {int? timestampMs}) {
    if (_isDisposed) return;
    _isStreaming = false;
    _hasCameraInterrupted = true;
    notifyCameraInterrupted(timestampMs: timestampMs);
  }

  /// Signals that the camera hardware stream has been reinitialized.
  ///
  /// Clears interruption flags. Timer remains paused until 2 verified-good frames are observed.
  void notifyCameraReinitialized() {
    if (_isDisposed) return;
    _stateMachine.notifyCameraReinitialized();
  }

  // ─── Side-Profile Triad Selection & Boundary Normalization ───────────────

  /// Selects the higher confidence side-profile triad and normalizes coordinates.
  ///
  /// Landmark indices:
  ///   Left: Shoulder (11), Hip (23), Ankle (27)
  ///   Right: Shoulder (12), Hip (24), Ankle (28)
  static PlankPoseLandmarks? extractSideProfileLandmarks({
    required List<RawPoseLandmark> landmarks,
    required double rawWidth,
    required double rawHeight,
    required int rotationDegrees,
    required bool isFrontCamera,
  }) {
    if (landmarks.isEmpty || rawWidth <= 0 || rawHeight <= 0) return null;

    final Map<int, RawPoseLandmark> map = {};
    for (final l in landmarks) {
      map[l.typeIndex] = l;
    }

    final lShoulder = map[11]; // PoseLandmarkType.leftShoulder
    final lHip = map[23];      // PoseLandmarkType.leftHip
    final lAnkle = map[27];    // PoseLandmarkType.leftAnkle

    final rShoulder = map[12]; // PoseLandmarkType.rightShoulder
    final rHip = map[24];      // PoseLandmarkType.rightHip
    final rAnkle = map[28];    // PoseLandmarkType.rightAnkle

    final bool hasLeft = lShoulder != null && lHip != null && lAnkle != null;
    final bool hasRight = rShoulder != null && rHip != null && rAnkle != null;

    if (!hasLeft && !hasRight) {
      return null;
    }

    final double leftConf = hasLeft
        ? (lShoulder.inFrameLikelihood +
                lHip.inFrameLikelihood +
                lAnkle.inFrameLikelihood) /
            3.0
        : -1.0;

    final double rightConf = hasRight
        ? (rShoulder.inFrameLikelihood +
                rHip.inFrameLikelihood +
                rAnkle.inFrameLikelihood) /
            3.0
        : -1.0;

    final selected = (leftConf >= rightConf)
        ? [lShoulder!, lHip!, lAnkle!]
        : [rShoulder!, rHip!, rAnkle!];

    final normS = CameraNormalizationTransform.normalize(
      rawX: selected[0].x,
      rawY: selected[0].y,
      rawWidth: rawWidth,
      rawHeight: rawHeight,
      confidence: selected[0].inFrameLikelihood,
      sensorOrientationDegrees: rotationDegrees,
      isFrontCamera: isFrontCamera,
    );

    final normH = CameraNormalizationTransform.normalize(
      rawX: selected[1].x,
      rawY: selected[1].y,
      rawWidth: rawWidth,
      rawHeight: rawHeight,
      confidence: selected[1].inFrameLikelihood,
      sensorOrientationDegrees: rotationDegrees,
      isFrontCamera: isFrontCamera,
    );

    final normA = CameraNormalizationTransform.normalize(
      rawX: selected[2].x,
      rawY: selected[2].y,
      rawWidth: rawWidth,
      rawHeight: rawHeight,
      confidence: selected[2].inFrameLikelihood,
      sensorOrientationDegrees: rotationDegrees,
      isFrontCamera: isFrontCamera,
    );

    if (normS == null || normH == null || normA == null) {
      return null;
    }

    return PlankPoseLandmarks(shoulder: normS, hip: normH, ankle: normA);
  }

  // ─── Buffer & Format Conversion Helpers ──────────────────────────────────

  /// Public accessor for Balance camera pipeline to reuse image extraction logic.
  static BalanceInputImageData? extractInputDataForBalance({
    required CameraImage image,
    required int sensorOrientation,
    required DeviceOrientation deviceOrientation,
    required bool isFrontCamera,
  }) =>
      _extractInputData(
        image: image,
        sensorOrientation: sensorOrientation,
        deviceOrientation: deviceOrientation,
        isFrontCamera: isFrontCamera,
      );

  static _InputImageData? _extractInputData({
    required CameraImage image,
    required int sensorOrientation,
    required DeviceOrientation deviceOrientation,
    required bool isFrontCamera,
  }) {
    final rotationInfo = computeMlKitRotation(
      sensorOrientation: sensorOrientation,
      deviceOrientation: deviceOrientation,
      lensDirection: isFrontCamera
          ? CameraLensDirection.front
          : CameraLensDirection.back,
    );

    // Path A: Single-plane NV21 on Android (CameraX native)
    if (defaultTargetPlatform == TargetPlatform.android &&
        image.format.group == ImageFormatGroup.nv21) {
      if (image.planes.isEmpty) return null;
      final plane = image.planes[0];
      final int rowStride = plane.bytesPerRow;
      if (image.width <= 0 ||
          image.height <= 0 ||
          image.width.isOdd ||
          image.height.isOdd ||
          rowStride <= 0 ||
          rowStride < image.width) {
        return null;
      }
      // NV21 layout: Y plane (height rows) + VU interleaved plane (height / 2 rows)
      final int totalRows = image.height + (image.height ~/ 2);
      final int minExpectedBytes = (totalRows - 1) * rowStride + image.width;
      if (plane.bytes.length < minExpectedBytes) {
        return null;
      }
      return _InputImageData(
        bytes: plane.bytes,
        width: image.width,
        height: image.height,
        rotation: rotationInfo.imageRotation,
        format: PlankImageFormat.nv21,
        bytesPerRow: rowStride,
        rotationCompensation: rotationInfo.rotationCompensation,
      );
    }

    // Path B: Single-plane BGRA8888 on iOS (AVFoundation native)
    if (defaultTargetPlatform == TargetPlatform.iOS &&
        image.format.group == ImageFormatGroup.bgra8888) {
      if (image.planes.isEmpty) return null;
      final plane = image.planes[0];
      final int rowStride = plane.bytesPerRow;
      final int minBytesPerRow = image.width * 4;
      if (image.width <= 0 ||
          image.height <= 0 ||
          rowStride <= 0 ||
          rowStride < minBytesPerRow) {
        return null;
      }
      final int minExpectedBytes = (image.height - 1) * rowStride + minBytesPerRow;
      if (plane.bytes.length < minExpectedBytes) {
        return null;
      }
      return _InputImageData(
        bytes: plane.bytes,
        width: image.width,
        height: image.height,
        rotation: rotationInfo.imageRotation,
        format: PlankImageFormat.bgra8888,
        bytesPerRow: rowStride,
        rotationCompensation: rotationInfo.rotationCompensation,
      );
    }

    // Path C: Multi-plane YUV420_888 on Android with deterministic NV21 conversion
    if (image.format.group == ImageFormatGroup.yuv420 &&
        image.planes.length >= 3) {
      final nv21Bytes = convertYuv420ToNv21(image);
      if (nv21Bytes == null) return null;

      return _InputImageData(
        bytes: nv21Bytes,
        width: image.width,
        height: image.height,
        rotation: rotationInfo.imageRotation,
        format: PlankImageFormat.nv21,
        bytesPerRow: image.width,
        rotationCompensation: rotationInfo.rotationCompensation,
      );
    }

    return null;
  }

  /// Converts a 3-plane YUV420_888 CameraImage into contiguous NV21 bytes.
  ///
  /// Strips row padding and handles subsampled pixel strides safely.
  /// Strictly rejects truncated, negative-stride, or malformed buffers without silent substitution.
  static Uint8List? convertYuv420ToNv21(CameraImage image) {
    final int width = image.width;
    final int height = image.height;

    // YUV420 requires even positive dimensions for 2x2 chroma subsampling
    if (width.isOdd || height.isOdd || width <= 0 || height <= 0) {
      return null;
    }

    if (image.planes.length < 3) {
      return null;
    }

    final Plane yPlane = image.planes[0];
    final Plane uPlane = image.planes[1];
    final Plane vPlane = image.planes[2];

    final int yRowStride = yPlane.bytesPerRow;
    if (yRowStride < width || yRowStride <= 0) return null;

    final int minRequiredYLength = (height - 1) * yRowStride + width;
    if (yPlane.bytes.length < minRequiredYLength) {
      return null; // Truncated Y plane
    }

    final int uvHeight = height ~/ 2;
    final int uvWidth = width ~/ 2;
    final int vRowStride = vPlane.bytesPerRow;
    final int uRowStride = uPlane.bytesPerRow;
    final int vPixelStride = vPlane.bytesPerPixel ?? 1;
    final int uPixelStride = uPlane.bytesPerPixel ?? 1;

    // Reject negative or invalid stride values
    if (vRowStride <= 0 || uRowStride <= 0 || vPixelStride <= 0 || uPixelStride <= 0) {
      return null;
    }

    // Row stride must be large enough to contain the row's sampled chroma pixels
    final int minChromaRowBytes = (uvWidth - 1) * vPixelStride + 1;
    if (vRowStride < minChromaRowBytes || uRowStride < minChromaRowBytes) {
      return null;
    }

    // Minimum required size for chroma planes:
    final int minRequiredVLength = (uvHeight - 1) * vRowStride + minChromaRowBytes;
    final int minRequiredULength = (uvHeight - 1) * uRowStride + minChromaRowBytes;
    if (vPlane.bytes.length < minRequiredVLength || uPlane.bytes.length < minRequiredULength) {
      return null;
    }

    final int ySize = width * height;
    final int uvSize = ySize ~/ 2;
    final Uint8List nv21 = Uint8List(ySize + uvSize);

    // 1. Copy Y plane (strip row padding)
    int targetIndex = 0;
    for (int row = 0; row < height; row++) {
      final int sourceRowStart = row * yRowStride;
      if (sourceRowStart + width > yPlane.bytes.length) {
        return null;
      }
      nv21.setRange(
        targetIndex,
        targetIndex + width,
        yPlane.bytes,
        sourceRowStart,
      );
      targetIndex += width;
    }

    // 2. Interleave Chroma: V then U for NV21
    for (int row = 0; row < uvHeight; row++) {
      final int vRowOffset = row * vRowStride;
      final int uRowOffset = row * uRowStride;

      for (int col = 0; col < uvWidth; col++) {
        final int vIndex = vRowOffset + (col * vPixelStride);
        final int uIndex = uRowOffset + (col * uPixelStride);

        // Strictly reject out-of-bounds chroma - NEVER substitute with 128
        if (vIndex >= vPlane.bytes.length || uIndex >= uPlane.bytes.length) {
          return null;
        }

        nv21[targetIndex++] = vPlane.bytes[vIndex]; // V first
        nv21[targetIndex++] = uPlane.bytes[uIndex]; // U second
      }
    }

    return nv21;
  }

  /// Computes ML Kit rotation and compensation degrees from sensor and device orientation.
  static ({PlankImageRotation imageRotation, int rotationCompensation})
      computeMlKitRotation({
    required int sensorOrientation,
    required DeviceOrientation deviceOrientation,
    required CameraLensDirection lensDirection,
  }) {
    int deviceDegrees;
    switch (deviceOrientation) {
      case DeviceOrientation.portraitUp:
        deviceDegrees = 0;
        break;
      case DeviceOrientation.landscapeLeft:
        deviceDegrees = 90;
        break;
      case DeviceOrientation.portraitDown:
        deviceDegrees = 180;
        break;
      case DeviceOrientation.landscapeRight:
        deviceDegrees = 270;
        break;
    }

    int rotationCompensation;
    if (lensDirection == CameraLensDirection.front) {
      rotationCompensation = (sensorOrientation + deviceDegrees) % 360;
    } else {
      rotationCompensation = (sensorOrientation - deviceDegrees + 360) % 360;
    }

    PlankImageRotation imageRotation;
    switch (rotationCompensation) {
      case 90:
        imageRotation = PlankImageRotation.rotation90deg;
        break;
      case 180:
        imageRotation = PlankImageRotation.rotation180deg;
        break;
      case 270:
        imageRotation = PlankImageRotation.rotation270deg;
        break;
      case 0:
      default:
        imageRotation = PlankImageRotation.rotation0deg;
        break;
    }

    return (
      imageRotation: imageRotation,
      rotationCompensation: rotationCompensation,
    );
  }

  // ─── AssessmentResult Formatting ─────────────────────────────────────────

  /// Builds a final [AssessmentResult] respecting camera-verified vs interrupted semantics.
  ///
  /// Criteria:
  ///   - Minimum 15.0s committed hold duration required for completed official results.
  ///   - Any interrupted session generates an Incomplete result regardless of duration.
  ///   - Voluntary holds under 15.0s generate an Incomplete result with insufficientDuration quality.
  ///   - Completed holds >= 15.0s produce camera_verified_plank with cameraPoseVerified quality.
  ///   - enduranceDurationSeconds is always null to match the manual Plank contract.
  AssessmentResult buildAssessmentResult({
    required String id,
    required String userId,
    required double normalizedScore,
    required String performanceRating,
    required String strengthHighlight,
    required String focusArea,
    required bool isDemoMode,
    bool isCompletedVoluntarily = true,
  }) {
    _stateMachine.closeOpenFault(
      timestampMs: _sessionStopwatch.elapsedMilliseconds,
    );

    final double durationSeconds = committedHoldSeconds;
    final int faultCount = _stateMachine.faultHistory.length;
    final int totalFaultPenaltyMs = _stateMachine.faultHistory.fold(
      0,
      (sum, r) => sum + r.durationMs,
    );

    final bool isCameraInterrupted = _hasCameraInterrupted ||
        _stateMachine.hasInterruptionOccurred ||
        _stateMachine.sessionState == PlankSessionState.cameraInterrupted;
    final bool isInterrupted = !isCompletedVoluntarily || isCameraInterrupted;
    final bool isUnderMinimumDuration = durationSeconds < 15.0;

    // 1. Interrupted or non-voluntary session: fail closed regardless of duration (even if >= 15s)
    if (isInterrupted) {
      return AssessmentResult(
        id: id,
        userId: userId,
        type: 'Endurance',
        rawMetric: durationSeconds,
        metricUnit: 's',
        normalizedScore: normalizedScore,
        performanceRating: 'Incomplete',
        strengthHighlight: strengthHighlight,
        focusArea: focusArea,
        timestamp: DateTime.now(),
        isDemoMode: isDemoMode,
        timingMethod: 'interrupted_camera_plank',
        protocolNotes:
            'Camera-Verified Plank Hold (Incomplete - Camera interrupted at ${durationSeconds.toStringAsFixed(1)}s hold)',
        enduranceProtocol: 'plank',
        enduranceDurationSeconds: null,
        sensorDataQuality: 'interrupted',
      );
    }

    // 2. Completed voluntarily without camera interruption, but held for under 15s:
    // Distinguish from camera-interrupted attempts!
    if (isUnderMinimumDuration) {
      return AssessmentResult(
        id: id,
        userId: userId,
        type: 'Endurance',
        rawMetric: durationSeconds,
        metricUnit: 's',
        normalizedScore: normalizedScore,
        performanceRating: 'Incomplete',
        strengthHighlight: strengthHighlight,
        focusArea: focusArea,
        timestamp: DateTime.now(),
        isDemoMode: isDemoMode,
        timingMethod: 'camera_verified_plank',
        protocolNotes:
            'Camera-Verified Plank Hold (Incomplete - Voluntary hold under 15s official minimum: ${durationSeconds.toStringAsFixed(1)}s)',
        enduranceProtocol: 'plank',
        enduranceDurationSeconds: null,
        sensorDataQuality: 'insufficientDuration',
      );
    }

    // 3. Completed official camera-verified result (duration >= 15.0s, voluntary, never interrupted)
    return AssessmentResult(
      id: id,
      userId: userId,
      type: 'Endurance',
      rawMetric: durationSeconds,
      metricUnit: 's',
      normalizedScore: normalizedScore,
      performanceRating: performanceRating,
      strengthHighlight: strengthHighlight,
      focusArea: focusArea,
      timestamp: DateTime.now(),
      isDemoMode: isDemoMode,
      timingMethod: 'camera_verified_plank',
      protocolNotes:
          'AI Camera-Verified Forearm Plank Hold ($faultCount faults corrected, ${(totalFaultPenaltyMs / 1000.0).toStringAsFixed(1)}s paused)',
      enduranceProtocol: 'plank',
      enduranceDurationSeconds: null,
      sensorDataQuality: 'cameraPoseVerified',
    );
  }

  // ─── Cleanup ─────────────────────────────────────────────────────────────

  void _emitSnapshot(PlankSessionSnapshot snapshot) {
    if (!_snapshotController.isClosed && !_isDisposed && _isSessionActive) {
      _snapshotController.add(snapshot);
    }
  }

  /// Safely disposes camera controller, detector adapter, and stream controllers.
  Future<void> dispose() async {
    _isDisposed = true;
    _isSessionActive = false;
    _isStreaming = false;
    _sessionStopwatch.stop();

    try {
      await _cameraController?.stopImageStream();
    } catch (_) {}

    // Deterministically await in-flight inference without arbitrary polling
    if (_currentInferenceFuture != null) {
      try {
        await _currentInferenceFuture;
      } catch (_) {}
    }

    _stateMachine.closeOpenFault(
      timestampMs: _sessionStopwatch.elapsedMilliseconds,
    );

    await _detectorAdapter.close();
    await _snapshotController.close();
  }
}

class BalanceInputImageData {
  final Uint8List bytes;
  final int width;
  final int height;
  final PlankImageRotation rotation;
  final PlankImageFormat format;
  final int bytesPerRow;
  final int rotationCompensation;

  const BalanceInputImageData({
    required this.bytes,
    required this.width,
    required this.height,
    required this.rotation,
    required this.format,
    required this.bytesPerRow,
    required this.rotationCompensation,
  });
}

typedef _InputImageData = BalanceInputImageData;
