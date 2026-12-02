import 'dart:math' as math;
// ignore: unnecessary_import
import 'dart:typed_data';

// Export the shared contract (enums, RawPoseLandmark, PlankPoseDetectorAdapter).
// Consumers that only need the contract can import this barrel directly.
export 'plank_pose_detection_contract.dart';

// Export platform-isolated MlKitPoseDetectorAdapter implementation.
// On native platforms (Android/iOS), uses Google ML Kit Pose Detection.
// On Web, compiles an isolated stub that throws UnsupportedError without
// loading unsupported native dependencies.
export 'plank_pose_detection_adapter_web.dart'
    if (dart.library.io) 'plank_pose_detection_adapter_io.dart';

// Pull in the contract types for use inside this file (MockPoseDetectorAdapter).
import 'plank_pose_detection_contract.dart';

/// In-memory mock adapter for deterministic unit and integration tests.
///
/// Candidate selection rules (mirror of the production IO adapter):
///   1. Each candidate pose must contain a complete left triad (11/23/27)
///      or a complete right triad (12/24/28) with finite coordinates and
///      likelihood ∈ [0.0, 1.0].  If it has neither, the candidate is skipped.
///   2. Duplicate landmark typeIndex values within a single candidate are
///      rejected; only the first occurrence is kept.
///   3. The candidate with the highest triad confidence is selected.
///      Landmark count and spatial span are only tie-breakers when triad
///      confidence values are exactly equal.
///   4. If no candidate passes the triad requirement, an empty list is
///      returned.  There is no poses.first fallback.
///   5. A single candidate pose is validated by the same rules as multiple
///      candidate poses.
class MockPoseDetectorAdapter implements PlankPoseDetectorAdapter {
  bool isClosed = false;
  int processCallCount = 0;

  /// Optional synthetic delay to simulate asynchronous native inference latency.
  Duration inferenceDelay = Duration.zero;

  /// Predetermined landmark outputs for a single-person frame.
  /// When [cannedCandidatePoses] is empty the single-pose selection path is
  /// exercised instead of the multi-candidate path.
  List<RawPoseLandmark> cannedLandmarks = [];

  /// Optional list of multiple candidate poses to simulate multi-person frames.
  List<List<RawPoseLandmark>> cannedCandidatePoses = [];

  /// Optional hook to simulate a native detector exception.
  Exception? throwOnProcess;

  @override
  Future<List<RawPoseLandmark>> detectPose({
    required Uint8List bytes,
    required int width,
    required int height,
    required PlankImageRotation rotation,
    required PlankImageFormat format,
    required int bytesPerRow,
  }) async {
    if (isClosed) return const [];
    processCallCount++;

    if (inferenceDelay > Duration.zero) {
      await Future.delayed(inferenceDelay);
    }

    if (throwOnProcess != null) {
      throw throwOnProcess!;
    }

    if (cannedCandidatePoses.isNotEmpty) {
      // Multi-candidate path
      return List.unmodifiable(selectBestCandidatePose(cannedCandidatePoses));
    }

    // Single-pose path: apply the same triad-required validation.
    if (cannedLandmarks.isEmpty) return const [];
    return List.unmodifiable(selectBestCandidatePose([cannedLandmarks]));
  }

  // ---------------------------------------------------------------------------
  // Candidate selection (pure Dart, deterministic, no platform dependency)
  // ---------------------------------------------------------------------------

  /// Selects the best candidate pose from [candidatePoses].
  ///
  /// Rules applied to each candidate:
  ///   • Deduplicate by typeIndex (first occurrence wins).
  ///   • Reject landmarks with non-finite x/y/z or non-finite / out-of-range
  ///     inFrameLikelihood.
  ///   • Require at least one complete side-profile triad:
  ///       Left:  11 (leftShoulder), 23 (leftHip), 27 (leftAnkle)
  ///       Right: 12 (rightShoulder), 24 (rightHip), 28 (rightAnkle)
  ///     If neither triad is complete, the candidate is skipped entirely.
  ///   • Primary selection criterion: maximum triad confidence across the
  ///     available triads (average inFrameLikelihood of the three landmarks).
  ///   • Tie-breaker when triad confidences are exactly equal: landmark spatial
  ///     span (bounding-box diagonal of all valid landmarks).
  ///   • If no candidate has a complete triad, returns an empty list.
  ///     There is no poses.first fallback.
  static List<RawPoseLandmark> selectBestCandidatePose(
    List<List<RawPoseLandmark>> candidatePoses,
  ) {
    if (candidatePoses.isEmpty) return const [];

    List<RawPoseLandmark>? bestCandidate;
    double bestTriadConf = -1.0;
    double bestSpan = -1.0;

    for (final rawPose in candidatePoses) {
      // Step 1: Deduplicate by typeIndex (first occurrence wins).
      final Map<int, RawPoseLandmark> deduped = {};
      for (final lm in rawPose) {
        deduped.putIfAbsent(lm.typeIndex, () => lm);
      }

      // Step 2: Validate each landmark — reject non-finite or out-of-range.
      final Map<int, RawPoseLandmark> valid = {};
      for (final entry in deduped.entries) {
        final lm = entry.value;
        if (!lm.x.isFinite || !lm.y.isFinite || !lm.z.isFinite) continue;
        if (!lm.inFrameLikelihood.isFinite) continue;
        if (lm.inFrameLikelihood < 0.0 || lm.inFrameLikelihood > 1.0) continue;
        valid[entry.key] = lm;
      }

      // Step 3: Require a complete side-profile triad.
      final lS = valid[11]; // leftShoulder
      final lH = valid[23]; // leftHip
      final lA = valid[27]; // leftAnkle
      final rS = valid[12]; // rightShoulder
      final rH = valid[24]; // rightHip
      final rA = valid[28]; // rightAnkle

      final bool hasLeft = lS != null && lH != null && lA != null;
      final bool hasRight = rS != null && rH != null && rA != null;

      if (!hasLeft && !hasRight) continue; // No valid triad — skip candidate.

      final double leftConf = hasLeft
          ? (lS.inFrameLikelihood +
                    lH.inFrameLikelihood +
                    lA.inFrameLikelihood) /
                3.0
          : -1.0;
      final double rightConf = hasRight
          ? (rS.inFrameLikelihood +
                    rH.inFrameLikelihood +
                    rA.inFrameLikelihood) /
                3.0
          : -1.0;

      final double triadConf = math.max(leftConf, rightConf);

      // Step 4: Compute spatial span as tie-breaker only.
      double minX = double.infinity;
      double maxX = -double.infinity;
      double minY = double.infinity;
      double maxY = -double.infinity;
      for (final lm in valid.values) {
        if (lm.x < minX) minX = lm.x;
        if (lm.x > maxX) maxX = lm.x;
        if (lm.y < minY) minY = lm.y;
        if (lm.y > maxY) maxY = lm.y;
      }
      final double span = (maxX > minX && maxY > minY)
          ? math.sqrt(
              (maxX - minX) * (maxX - minX) + (maxY - minY) * (maxY - minY),
            )
          : 0.0;

      // Step 5: Select by triad confidence first; span only breaks exact ties.
      final bool betterTriad = triadConf > bestTriadConf;
      final bool sameTriadBetterSpan =
          triadConf == bestTriadConf && span > bestSpan;

      if (betterTriad || sameTriadBetterSpan) {
        bestTriadConf = triadConf;
        bestSpan = span;
        bestCandidate = valid.values.toList();
      }
    }

    // No candidate had a complete triad — return empty, never fall back.
    return bestCandidate ?? const [];
  }

  @override
  Future<void> close() async {
    isClosed = true;
  }
}
