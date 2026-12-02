import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:google_mlkit_pose_detection/google_mlkit_pose_detection.dart';
// Import the shared contract directly — NOT the barrel — to avoid a circular
// dependency (barrel conditionally exports this file).
import 'plank_pose_detection_contract.dart';

/// Production adapter wrapping Google ML Kit Pose Detection on native platforms (Android/iOS).
class MlKitPoseDetectorAdapter implements PlankPoseDetectorAdapter {
  PoseDetector? _detector;
  bool _isClosed = false;

  MlKitPoseDetectorAdapter({
    PoseDetectorOptions? options,
  }) {
    _detector = PoseDetector(
      options: options ??
          PoseDetectorOptions(
            mode: PoseDetectionMode.stream,
            model: PoseDetectionModel.base,
          ),
    );
  }

  @override
  Future<List<RawPoseLandmark>> detectPose({
    required Uint8List bytes,
    required int width,
    required int height,
    required PlankImageRotation rotation,
    required PlankImageFormat format,
    required int bytesPerRow,
  }) async {
    final detector = _detector;
    if (detector == null || _isClosed) {
      return const [];
    }

    final inputImage = InputImage.fromBytes(
      bytes: bytes,
      metadata: InputImageMetadata(
        size: Size(width.toDouble(), height.toDouble()),
        rotation: _mapRotation(rotation),
        format: _mapFormat(format),
        bytesPerRow: bytesPerRow,
      ),
    );

    try {
      final List<Pose> poses = await detector.processImage(inputImage);
      if (_isClosed || poses.isEmpty) return const [];

      // Deterministic primary athlete selection (triad-required, no poses.first fallback).
      final primaryPose = selectPrimaryPose(poses);
      if (primaryPose == null) return const [];

      final List<RawPoseLandmark> results = [];
      for (final entry in primaryPose.landmarks.entries) {
        results.add(RawPoseLandmark(
          typeIndex: entry.value.type.index,
          x: entry.value.x,
          y: entry.value.y,
          z: entry.value.z,
          inFrameLikelihood: entry.value.likelihood,
        ));
      }
      return results;
    } catch (e) {
      if (_isClosed) return const [];
      rethrow;
    }
  }

  // ---------------------------------------------------------------------------
  // Primary pose selection
  //
  // Rules:
  //   1. A pose must have a complete left triad (11/23/27) or right triad
  //      (12/24/28) with finite coordinates and likelihood ∈ [0.0, 1.0].
  //      A single-person frame is validated by the same rules — there is no
  //      early return for poses.length == 1.
  //   2. Primary ranking criterion: triad confidence (mean likelihood of the
  //      three triad landmarks).
  //   3. Tie-breaker: landmark bounding-box diagonal span across all valid
  //      landmarks in the pose.
  //   4. If no pose has a complete valid triad, returns null.
  //      There is no poses.first fallback.
  // ---------------------------------------------------------------------------

  /// Deterministically selects the intended athlete when multiple people are detected.
  ///
  /// Evaluates candidates using key forearm plank landmarks:
  ///   Left triad:  11 (shoulder), 23 (hip), 27 (ankle)
  ///   Right triad: 12 (shoulder), 24 (hip), 28 (ankle)
  @visibleForTesting
  static Pose? selectPrimaryPose(List<Pose> poses) {
    if (poses.isEmpty) return null;

    Pose? bestPose;
    double bestTriadConf = -1.0;
    double bestSpan = -1.0;

    for (final pose in poses) {
      final landmarks = pose.landmarks;

      bool isValidLandmark(PoseLandmark? lm) {
        if (lm == null) return false;
        if (!lm.x.isFinite || !lm.y.isFinite || !lm.z.isFinite) return false;
        if (!lm.likelihood.isFinite) return false;
        if (lm.likelihood < 0.0 || lm.likelihood > 1.0) return false;
        return true;
      }

      final lS = isValidLandmark(landmarks[PoseLandmarkType.leftShoulder])
          ? landmarks[PoseLandmarkType.leftShoulder]
          : null;
      final lH = isValidLandmark(landmarks[PoseLandmarkType.leftHip])
          ? landmarks[PoseLandmarkType.leftHip]
          : null;
      final lA = isValidLandmark(landmarks[PoseLandmarkType.leftAnkle])
          ? landmarks[PoseLandmarkType.leftAnkle]
          : null;

      final rS = isValidLandmark(landmarks[PoseLandmarkType.rightShoulder])
          ? landmarks[PoseLandmarkType.rightShoulder]
          : null;
      final rH = isValidLandmark(landmarks[PoseLandmarkType.rightHip])
          ? landmarks[PoseLandmarkType.rightHip]
          : null;
      final rA = isValidLandmark(landmarks[PoseLandmarkType.rightAnkle])
          ? landmarks[PoseLandmarkType.rightAnkle]
          : null;

      final bool hasLeft = lS != null && lH != null && lA != null;
      final bool hasRight = rS != null && rH != null && rA != null;

      // Require at least one complete triad — no triad, no selection.
      if (!hasLeft && !hasRight) continue;

      final double leftConf = hasLeft
          ? (lS.likelihood + lH.likelihood + lA.likelihood) / 3.0
          : -1.0;
      final double rightConf = hasRight
          ? (rS.likelihood + rH.likelihood + rA.likelihood) / 3.0
          : -1.0;

      final double triadConf = math.max(leftConf, rightConf);

      // Spatial span: tie-breaker only.
      double minX = double.infinity;
      double maxX = -double.infinity;
      double minY = double.infinity;
      double maxY = -double.infinity;

      for (final lm in landmarks.values) {
        if (!isValidLandmark(lm)) continue;
        if (lm.x < minX) minX = lm.x;
        if (lm.x > maxX) maxX = lm.x;
        if (lm.y < minY) minY = lm.y;
        if (lm.y > maxY) maxY = lm.y;
      }

      final double span = (maxX > minX && maxY > minY)
          ? math.sqrt((maxX - minX) * (maxX - minX) + (maxY - minY) * (maxY - minY))
          : 0.0;

      final bool betterTriad = triadConf > bestTriadConf;
      final bool sameTriadBetterSpan =
          triadConf == bestTriadConf && span > bestSpan;

      if (betterTriad || sameTriadBetterSpan) {
        bestTriadConf = triadConf;
        bestSpan = span;
        bestPose = pose;
      }
    }

    // No pose had a complete valid triad — return null, never fall back.
    return bestPose;
  }

  static InputImageRotation _mapRotation(PlankImageRotation rotation) {
    switch (rotation) {
      case PlankImageRotation.rotation90deg:
        return InputImageRotation.rotation90deg;
      case PlankImageRotation.rotation180deg:
        return InputImageRotation.rotation180deg;
      case PlankImageRotation.rotation270deg:
        return InputImageRotation.rotation270deg;
      case PlankImageRotation.rotation0deg:
        return InputImageRotation.rotation0deg;
    }
  }

  static InputImageFormat _mapFormat(PlankImageFormat format) {
    switch (format) {
      case PlankImageFormat.nv21:
        return InputImageFormat.nv21;
      case PlankImageFormat.bgra8888:
        return InputImageFormat.bgra8888;
      case PlankImageFormat.yuv420:
        return InputImageFormat.yuv420;
    }
  }

  @override
  Future<void> close() async {
    _isClosed = true;
    final detector = _detector;
    _detector = null;
    await detector?.close();
  }
}
