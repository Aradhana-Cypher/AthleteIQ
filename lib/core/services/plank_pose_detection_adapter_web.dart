// ignore: unnecessary_import
import 'dart:typed_data';
// Import the shared contract directly — NOT the barrel — to avoid a circular
// dependency (barrel conditionally exports this file).
import 'plank_pose_detection_contract.dart';

/// Web-isolated stub for Google ML Kit Pose Detection.
///
/// On Web targets, Google ML Kit native libraries are unavailable.
/// This stub ensures compilation succeeds without resolving native ML Kit code,
/// allowing pure Dart geometry and manual stopwatch flows to operate smoothly.
class MlKitPoseDetectorAdapter implements PlankPoseDetectorAdapter {
  MlKitPoseDetectorAdapter();

  @override
  Future<List<RawPoseLandmark>> detectPose({
    required Uint8List bytes,
    required int width,
    required int height,
    required PlankImageRotation rotation,
    required PlankImageFormat format,
    required int bytesPerRow,
  }) {
    throw UnsupportedError(
      'Google ML Kit Pose Detection is not supported on Web. Use manual stopwatch mode.',
    );
  }

  @override
  Future<void> close() async {
    // No-op on Web
  }
}
