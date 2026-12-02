import 'dart:async';
import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import '../../models/assessment_result.dart';
import 'balance_geometry_engine.dart';
import 'balance_stability_service.dart';
import 'plank_camera_pose_service.dart' show PlankCameraPoseService;
import 'plank_pose_detection_adapter.dart';

// ---------------------------------------------------------------------------
// Batch 3B-3: Balance Camera Pose Orchestration Service
//
// Pure Dart service that wires together:
//   • The existing camera frame pipeline (image streaming, NV21/BGRA8888/YUV420
//     conversion, ML Kit rotation computation) from PlankCameraPoseService
//   • A dedicated upright standing pose candidate selector
//   • BalanceGeometryEngine (Batch 3B-1)
//   • BalanceStabilityService (Batch 3B-2)
//
// This service is fully independent of PlankCameraPoseService — it does NOT
// share state, state machines, or snapshot streams with the Plank pipeline.
//
// Platform compatibility:
//   • Android/iOS: Full ML Kit pose detection + camera streaming.
//   • Web: Throws UnsupportedPlatformException from the ML Kit adapter —
//     callers must check kIsWeb and not invoke the service on Web.
//     The Web build compiles cleanly because only the contract barrel is
//     imported here (no dart:io types in this file).
// ---------------------------------------------------------------------------

/// Immutable per-frame output snapshot from [BalanceCameraPoseService].
class BalanceSessionSnapshot {
  /// Current stability state.
  final BalanceStabilityState stabilityState;

  /// Official committed hold duration in seconds. Non-decreasing.
  final double committedHoldSeconds;

  /// Exponentially smoothed torso sway in degrees.
  final double swayIntensity;

  /// Raw torso inclination from vertical for the last valid frame (degrees).
  final double torsoInclinationDegrees;

  /// Raw pelvic tilt for the last valid frame (degrees).
  final double pelvicTiltDegrees;

  /// Contextual human-readable feedback message for UI.
  final String feedbackMessage;

  /// Whether the camera was successfully initialized and is active.
  final bool isCameraAvailable;

  /// Whether the most recent frame produced a valid pose geometry result.
  final bool isPoseValid;

  /// Whether loss of balance has been confirmed.
  final bool isBalanceLost;

  const BalanceSessionSnapshot({
    required this.stabilityState,
    required this.committedHoldSeconds,
    required this.swayIntensity,
    required this.torsoInclinationDegrees,
    required this.pelvicTiltDegrees,
    required this.feedbackMessage,
    required this.isCameraAvailable,
    required this.isPoseValid,
    required this.isBalanceLost,
  });

  /// Factory for interrupted, permission-denied, or initialization-failed states.
  factory BalanceSessionSnapshot.unavailable({
    String reason = 'Camera unavailable',
    BalanceStabilityState state = BalanceStabilityState.cameraInterrupted,
    double committedHoldSeconds = 0.0,
  }) {
    return BalanceSessionSnapshot(
      stabilityState: state,
      committedHoldSeconds: committedHoldSeconds,
      swayIntensity: 0.0,
      torsoInclinationDegrees: 0.0,
      pelvicTiltDegrees: 0.0,
      feedbackMessage: reason,
      isCameraAvailable: false,
      isPoseValid: false,
      isBalanceLost: false,
    );
  }
}

/// Exception thrown when camera or pose detection is requested on an unsupported platform.
class UnsupportedPlatformException implements Exception {
  final String message;
  const UnsupportedPlatformException([
    this.message = 'Camera-based Balance is not supported on this platform',
  ]);
  @override
  String toString() => 'UnsupportedPlatformException: $message';
}

/// Exception thrown when camera permission has been denied by the user or OS.
class CameraPermissionDeniedException implements Exception {
  final String message;
  const CameraPermissionDeniedException([
    this.message = 'Camera permission was denied',
  ]);
  @override
  String toString() => 'CameraPermissionDeniedException: $message';
}

/// Exception thrown when no suitable camera hardware is available on the device.
class CameraUnavailableException implements Exception {
  final String message;
  const CameraUnavailableException([
    this.message = 'No suitable camera hardware is available',
  ]);
  @override
  String toString() => 'CameraUnavailableException: $message';
}

/// Balance camera orchestration service.
///
/// Manages the complete lifecycle of:
///   1. Camera frame streaming (reusing the Plank pipeline's format-conversion helpers)
///   2. Upright-standing pose candidate selection (distinct from Plank's side-profile selector)
///   3. BalanceGeometryEngine evaluation
///   4. BalanceStabilityService state machine
///   5. BalanceSessionSnapshot broadcast stream for UI
class BalanceCameraPoseService {
  final PlankPoseDetectorAdapter _detectorAdapter;
  final BalanceGeometryEngine _geometryEngine;
  final BalanceStabilityService _stabilityService;
  final BalanceStanceLeg _stanceLeg;

  // Lifecycle flags
  bool _isDisposed = false;
  bool _isSessionActive = false;
  bool _isStreaming = false;
  bool _isProcessingFrame = false;
  bool _isStartingSession = false;
  bool _isRestartingStream = false;
  bool _hasCameraInterrupted = false;

  // Concurrency guard
  Future<void>? _currentInferenceFuture;

  // Monotonic session timer
  final Stopwatch _sessionStopwatch = Stopwatch();

  // Snapshot broadcast stream
  final StreamController<BalanceSessionSnapshot> _snapshotController =
      StreamController<BalanceSessionSnapshot>.broadcast();

  // Camera references
  CameraController? _cameraController;
  CameraDescription? _cameraDescription;
  DeviceOrientation? _currentDeviceOrientation;

  // Track last valid geometry for snapshot continuity
  double _lastTorsoInclination = 0.0;
  double _lastPelvicTilt = 0.0;

  BalanceCameraPoseService({
    required BalanceStanceLeg stanceLeg,
    PlankPoseDetectorAdapter? detectorAdapter,
    BalanceGeometryEngine? geometryEngine,
    BalanceStabilityService? stabilityService,
  })  : _stanceLeg = stanceLeg,
        _detectorAdapter = detectorAdapter ?? MlKitPoseDetectorAdapter(),
        _geometryEngine = geometryEngine ?? BalanceGeometryEngine(),
        _stabilityService = stabilityService ?? BalanceStabilityService();

  // ─── Public Getters ──────────────────────────────────────────────────────

  /// Broadcast stream of real-time session snapshots for UI rendering.
  Stream<BalanceSessionSnapshot> get sessionStream =>
      _snapshotController.stream;

  /// Whether the session is currently active.
  bool get isSessionActive => _isSessionActive && !_isDisposed;

  /// Whether the camera image stream is running.
  bool get isStreaming => _isStreaming && !_isDisposed;

  /// Current confirmed stability state.
  BalanceStabilityState get currentState => _stabilityService.state;

  /// Official committed hold duration in seconds.
  double get committedHoldSeconds => _stabilityService.committedHoldSeconds;

  /// Whether camera stream was interrupted during this session.
  bool get hasCameraInterrupted => _hasCameraInterrupted;

  // ─── Orientation Control ─────────────────────────────────────────────────

  /// Updates the current device orientation from sensor or system callbacks.
  void updateDeviceOrientation(DeviceOrientation orientation) {
    _currentDeviceOrientation = orientation;
  }

  // ─── Session Lifecycle ───────────────────────────────────────────────────

  /// Starts the balance camera session.
  ///
  /// Callers must already hold a successfully initialized [CameraController].
  /// Throws [UnsupportedPlatformException] if called from Web.
  Future<void> startSession({
    required CameraController cameraController,
    required CameraDescription cameraDescription,
  }) async {
    if (kIsWeb) {
      throw const UnsupportedPlatformException(
        'Camera-verified Balance is not available on Web. Use Manual Balance.',
      );
    }
    if (_isDisposed) return;
    if (_isSessionActive || _isStreaming || _isStartingSession) return;
    _isStartingSession = true;

    _cameraController = cameraController;
    _cameraDescription = cameraDescription;
    _geometryEngine.reset();
    _stabilityService.reset();

    try {
      await _cameraController!.startImageStream(_handleFrame);
      _isStreaming = true;
      _isSessionActive = true;
      _sessionStopwatch.reset();
      _sessionStopwatch.start();
    } catch (e) {
      _isStreaming = false;
      _isSessionActive = false;
      _sessionStopwatch.stop();
      rethrow;
    } finally {
      _isStartingSession = false;
    }
  }

  /// Test-only: activates session state without a live camera stream.
  void startSessionForTesting({
    CameraDescription? cameraDescription,
    DeviceOrientation? deviceOrientation,
    BalanceGeometryEngine? geometryEngine,
  }) {
    if (_isDisposed) return;
    _cameraDescription = cameraDescription;
    _currentDeviceOrientation = deviceOrientation;
    _isSessionActive = true;
    _isStreaming = true;
    _sessionStopwatch.reset();
    _sessionStopwatch.start();
  }

  /// Restarts the camera image stream after an interruption.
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

      await _cameraController!.startImageStream(_handleFrame);
      _isStreaming = true;
      _isSessionActive = true;
      _stabilityService.notifyCameraReinitialized();
    } catch (e) {
      _isStreaming = false;
      rethrow;
    } finally {
      _isRestartingStream = false;
    }
  }

  // ─── Camera Interruption Signals ─────────────────────────────────────────

  /// Signals that the camera stream was interrupted (app backgrounded, call, etc.).
  BalanceSessionSnapshot notifyCameraInterrupted({int? timestampMs}) {
    _hasCameraInterrupted = true;
    if (_isDisposed) return _buildSnapshot(isCamera: false);
    _isStreaming = false;
    final int elapsed = _sessionStopwatch.elapsedMilliseconds;
    final int ts = timestampMs ?? elapsed;
    final stabilitySnap = _stabilityService.notifyCameraInterrupted(timestampMs: ts);
    final snap = _fromStabilitySnapshot(stabilitySnap, isCameraAvailable: false);
    _emitSnapshot(snap);
    return snap;
  }

  /// Signals that the camera hardware/stream has been reinitialized.
  void notifyCameraReinitialized() {
    if (_isDisposed) return;
    _stabilityService.notifyCameraReinitialized();
  }

  // ─── Core Frame Processing ───────────────────────────────────────────────

  void _handleFrame(CameraImage image) {
    processImageFrame(image);
  }

  /// Processes a single camera image buffer frame.
  Future<void> processImageFrame(
    CameraImage image, {
    int? injectedTimestampMs,
    DeviceOrientation? deviceOrientation,
  }) async {
    if (_isProcessingFrame || !_isSessionActive || _isDisposed) return;
    _isProcessingFrame = true;

    final completer = Completer<void>();
    _currentInferenceFuture = completer.future;

    final int frameTimestampMs =
        injectedTimestampMs ?? _sessionStopwatch.elapsedMilliseconds;

    try {
      final DeviceOrientation effectiveOrientation = deviceOrientation ??
          _currentDeviceOrientation ??
          _cameraController?.value.deviceOrientation ??
          DeviceOrientation.portraitUp;

      final int sensorOrientation =
          _cameraDescription?.sensorOrientation ?? 90;
      final bool isFrontCamera =
          _cameraDescription?.lensDirection == CameraLensDirection.front;

      // Reuse Plank pipeline's proven format-conversion helper
      final inputData = PlankCameraPoseService.extractInputDataForBalance(
        image: image,
        sensorOrientation: sensorOrientation,
        deviceOrientation: effectiveOrientation,
        isFrontCamera: isFrontCamera,
      );

      if (inputData == null) {
        if (_isDisposed || !_isSessionActive) return;
        final geomResult = BalanceGeometryResult.invalid(
          reason: 'One or more required balance landmarks are missing from frame',
        );
        final stabilitySnap = _stabilityService.processFrame(
          geomResult,
          timestampMs: frameTimestampMs,
        );
        _emitSnapshot(_fromStabilitySnapshot(stabilitySnap, isCameraAvailable: true));
        return;
      }

      // Invoke pose detection
      final List<RawPoseLandmark> rawLandmarks = await _detectorAdapter.detectPose(
        bytes: inputData.bytes,
        width: inputData.width,
        height: inputData.height,
        rotation: inputData.rotation,
        format: inputData.format,
        bytesPerRow: inputData.bytesPerRow,
      );

      if (_isDisposed || !_isSessionActive) return;

      // Upright pose candidate selection (distinct from Plank's horizontal selector)
      final List<RawPoseLandmark> normalizedLandmarks = extractUprightLandmarks(
        rawLandmarks: rawLandmarks,
        rawWidth: inputData.width.toDouble(),
        rawHeight: inputData.height.toDouble(),
        rotationDegrees: inputData.rotationCompensation,
        isFrontCamera: isFrontCamera,
        stanceLeg: _stanceLeg,
      );

      if (_isDisposed || !_isSessionActive) return;

      // Balance geometry evaluation
      final geomResult = _geometryEngine.evaluate(
        landmarks: normalizedLandmarks,
        stanceLeg: _stanceLeg,
      );

      if (geomResult.isValid) {
        _lastTorsoInclination = geomResult.torsoInclinationDegrees;
        _lastPelvicTilt = geomResult.pelvicTiltDegrees;
      }

      if (_isDisposed || !_isSessionActive) return;

      // Stability state machine
      final stabilitySnap = _stabilityService.processFrame(
        geomResult,
        timestampMs: frameTimestampMs,
      );

      _emitSnapshot(_fromStabilitySnapshot(stabilitySnap, isCameraAvailable: true));
    } catch (error) {
      if (_isDisposed || !_isSessionActive) return;
      final geomResult = BalanceGeometryResult.invalid(
        reason: 'Transient pose detector error: $error',
      );
      final stabilitySnap =
          _stabilityService.processFrame(geomResult, timestampMs: frameTimestampMs);
      _emitSnapshot(_fromStabilitySnapshot(stabilitySnap, isCameraAvailable: true));
    } finally {
      _isProcessingFrame = false;
      if (!completer.isCompleted) completer.complete();
    }
  }

  /// Processes an already-normalized landmark list directly (for unit tests).
  void processLandmarksForTesting(
    List<RawPoseLandmark> landmarks, {
    required int timestampMs,
  }) {
    if (_isDisposed || !_isSessionActive) return;

    final geomResult = _geometryEngine.evaluate(
      landmarks: landmarks,
      stanceLeg: _stanceLeg,
    );

    if (geomResult.isValid) {
      _lastTorsoInclination = geomResult.torsoInclinationDegrees;
      _lastPelvicTilt = geomResult.pelvicTiltDegrees;
    }

    final stabilitySnap = _stabilityService.processFrame(
      geomResult,
      timestampMs: timestampMs,
    );
    _emitSnapshot(_fromStabilitySnapshot(stabilitySnap, isCameraAvailable: true));
  }

  // ─── Upright Pose Candidate Selection ────────────────────────────────────

  /// Selects the best upright standing pose and normalizes landmark coordinates.
  ///
  /// Unlike the Plank side-profile selector, this evaluates a frontal full-body
  /// upright stance. It requires at minimum:
  ///   • Both shoulders (11, 12) and both hips (23, 24) with the torso vertical.
  ///   • Both ankle landmarks (27, 28) for stance/lifted foot analysis.
  ///   • Optional knees (25, 26) are passed through when available.
  ///
  /// Coordinate normalization uses the same CameraNormalizationTransform as Plank.
  @visibleForTesting
  static List<RawPoseLandmark> extractUprightLandmarks({
    required List<RawPoseLandmark> rawLandmarks,
    required double rawWidth,
    required double rawHeight,
    required int rotationDegrees,
    required bool isFrontCamera,
    required BalanceStanceLeg stanceLeg,
  }) {
    if (rawLandmarks.isEmpty || rawWidth <= 0 || rawHeight <= 0) return const [];

    // Required balance landmark type indices
    const Set<int> requiredIndices = {11, 12, 23, 24, 27, 28};

    // Build a deduplicated index → highest-confidence map
    final Map<int, RawPoseLandmark> best = {};
    for (final lm in rawLandmarks) {
      final existing = best[lm.typeIndex];
      if (existing == null ||
          lm.inFrameLikelihood > existing.inFrameLikelihood) {
        best[lm.typeIndex] = lm;
      }
    }

    // Verify all required landmarks are present and have valid confidence
    for (final idx in requiredIndices) {
      final lm = best[idx];
      if (lm == null ||
          lm.inFrameLikelihood.isNaN ||
          lm.inFrameLikelihood.isInfinite ||
          lm.inFrameLikelihood < 0.0 ||
          lm.inFrameLikelihood > 1.0) {
        return const []; // Reject: required landmark missing or invalid
      }
    }

    // Confidence score: mean of key bilateral landmarks (shoulders + hips + stance ankle)
    final int stanceAnkleIdx =
        stanceLeg == BalanceStanceLeg.left ? 27 : 28;
    final int liftedAnkleIdx =
        stanceLeg == BalanceStanceLeg.left ? 28 : 27;

    final double torsoConfidence = (
      best[11]!.inFrameLikelihood +
      best[12]!.inFrameLikelihood +
      best[23]!.inFrameLikelihood +
      best[24]!.inFrameLikelihood +
      best[stanceAnkleIdx]!.inFrameLikelihood +
      best[liftedAnkleIdx]!.inFrameLikelihood
    ) / 6.0;

    // Reject frames where mean torso confidence is below the geometry engine threshold
    if (torsoConfidence < BalanceGeometryEngine.defaultMinLandmarkConfidence) {
      return const [];
    }

    // Normalize all required + optional landmarks
    final List<RawPoseLandmark> normalized = [];
    // All indices to normalize (required + optional knees 25/26)
    final indiciesToNormalize = [...requiredIndices, 25, 26];

    for (final idx in indiciesToNormalize) {
      final lm = best[idx];
      if (lm == null) continue; // Optional landmarks may be absent

      if (lm.x.isNaN ||
          lm.x.isInfinite ||
          lm.y.isNaN ||
          lm.y.isInfinite) {
        continue;
      }

      // Normalize raw pixel coordinates into display-space [0, 1]
      double normX = lm.x / rawWidth;
      double normY = lm.y / rawHeight;

      // Apply sensor rotation compensation
      double rotX;
      double rotY;
      switch (rotationDegrees) {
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
        default:
          rotX = normX;
          rotY = normY;
      }

      // Mirror for front camera
      if (isFrontCamera) {
        rotX = 1.0 - rotX;
      }

      // Reject coordinates that land outside normalized bounds
      if (rotX < 0.0 || rotX > 1.0 || rotY < 0.0 || rotY > 1.0) continue;

      normalized.add(RawPoseLandmark(
        typeIndex: idx,
        x: rotX,
        y: rotY,
        z: lm.z,
        inFrameLikelihood: lm.inFrameLikelihood,
      ));
    }

    // Final check: all 6 required landmarks must have been normalized
    final normalizedIndices = normalized.map((e) => e.typeIndex).toSet();
    if (!normalizedIndices.containsAll(requiredIndices)) return const [];

    return normalized;
  }

  // ─── Snapshot Helpers ────────────────────────────────────────────────────

  void _emitSnapshot(BalanceSessionSnapshot snap) {
    if (!_snapshotController.isClosed && !_isDisposed) {
      _snapshotController.add(snap);
    }
  }

  BalanceSessionSnapshot _fromStabilitySnapshot(
    BalanceStabilitySnapshot s, {
    required bool isCameraAvailable,
  }) {
    return BalanceSessionSnapshot(
      stabilityState: s.currentState,
      committedHoldSeconds: s.committedHoldSeconds,
      swayIntensity: s.smoothedSway,
      torsoInclinationDegrees: _lastTorsoInclination,
      pelvicTiltDegrees: _lastPelvicTilt,
      feedbackMessage: s.feedbackMessage,
      isCameraAvailable: isCameraAvailable,
      isPoseValid: s.isValidObservation,
      isBalanceLost: s.isBalanceLost,
    );
  }

  BalanceSessionSnapshot _buildSnapshot({required bool isCamera}) {
    final s = _stabilityService.currentSnapshot;
    return _fromStabilitySnapshot(s, isCameraAvailable: isCamera);
  }

  // ─── Result Generation ───────────────────────────────────────────────────

  /// Builds an [AssessmentResult] from the final state of this balance camera session.
  ///
  /// Enforces protocol consistency:
  ///   - Minimum 3.0s committed hold duration required for completed official results.
  ///   - Any interrupted session generates an Incomplete result regardless of duration.
  ///   - Voluntary holds under 3.0s generate an Incomplete result with insufficientDuration quality.
  ///   - Completed holds >= 3.0s produce camera_verified_balance with cameraPoseVerified quality.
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
    final double durationSeconds = committedHoldSeconds;
    final bool isCameraInterrupted = _hasCameraInterrupted ||
        currentState == BalanceStabilityState.cameraInterrupted;
    final bool isInterrupted = !isCompletedVoluntarily || isCameraInterrupted;
    final bool isUnderMinimumDuration = durationSeconds < 3.0;

    final sway = _stabilityService.currentSnapshot.smoothedSway;
    final torso = _lastTorsoInclination;
    final pelvic = _lastPelvicTilt;

    // 1. Interrupted session: fail closed regardless of duration
    if (isInterrupted) {
      return AssessmentResult(
        id: id,
        userId: userId,
        type: 'Balance',
        rawMetric: durationSeconds,
        metricUnit: 's',
        normalizedScore: normalizedScore,
        performanceRating: 'Incomplete',
        strengthHighlight: strengthHighlight,
        focusArea: focusArea,
        timestamp: DateTime.now(),
        isDemoMode: isDemoMode,
        timingMethod: 'interrupted_camera_balance',
        protocolNotes:
            'Camera-Verified Balance Test (Incomplete - Camera interrupted at ${durationSeconds.toStringAsFixed(1)}s hold)',
        sensorDataQuality: 'interrupted',
        balanceSwayIntensity: sway,
        balanceTorsoInclination: torso,
        balancePelvicTilt: pelvic,
      );
    }

    // 2. Completed voluntarily without camera interruption, but held for under 3.0s:
    if (isUnderMinimumDuration) {
      return AssessmentResult(
        id: id,
        userId: userId,
        type: 'Balance',
        rawMetric: durationSeconds,
        metricUnit: 's',
        normalizedScore: normalizedScore,
        performanceRating: 'Incomplete',
        strengthHighlight: strengthHighlight,
        focusArea: focusArea,
        timestamp: DateTime.now(),
        isDemoMode: isDemoMode,
        timingMethod: 'camera_verified_balance',
        protocolNotes:
            'Camera-Verified Balance Test (Incomplete - Voluntary hold under 3.0s minimum: ${durationSeconds.toStringAsFixed(1)}s)',
        sensorDataQuality: 'insufficientDuration',
        balanceSwayIntensity: sway,
        balanceTorsoInclination: torso,
        balancePelvicTilt: pelvic,
      );
    }

    // 3. Completed official camera-verified result (duration >= 3.0s, voluntary, never interrupted)
    return AssessmentResult(
      id: id,
      userId: userId,
      type: 'Balance',
      rawMetric: durationSeconds,
      metricUnit: 's',
      normalizedScore: normalizedScore,
      performanceRating: performanceRating,
      strengthHighlight: strengthHighlight,
      focusArea: focusArea,
      timestamp: DateTime.now(),
      isDemoMode: isDemoMode,
      timingMethod: 'camera_verified_balance',
      protocolNotes:
          'AI Camera-Verified Single-Leg Stance Balance Test (${_stanceLeg.name} leg • sway: ${sway.toStringAsFixed(1)}°)',
      sensorDataQuality: 'cameraPoseVerified',
      balanceSwayIntensity: sway,
      balanceTorsoInclination: torso,
      balancePelvicTilt: pelvic,
    );
  }

  // ─── Disposal ────────────────────────────────────────────────────────────

  /// Safely disposes all camera, detector, and stream resources.
  Future<void> dispose() async {
    _isDisposed = true;
    _isSessionActive = false;
    _isStreaming = false;
    _sessionStopwatch.stop();

    try {
      await _cameraController?.stopImageStream();
    } catch (_) {}

    // Await in-flight inference before releasing detector
    if (_currentInferenceFuture != null) {
      try {
        await _currentInferenceFuture;
      } catch (_) {}
    }

    await _detectorAdapter.close();
    await _snapshotController.close();
  }
}
