// ignore: unnecessary_import
import 'dart:typed_data';

// ---------------------------------------------------------------------------
// Batch 3A-3: Shared Pose Detection Contract
//
// Pure Dart. Zero platform dependencies. Imported by both the IO adapter and
// the Web stub so that neither file needs to import the main adapter barrel,
// breaking the otherwise-circular export chain:
//
//   plank_pose_detection_adapter.dart   (barrel / conditional export)
//     └─ exports plank_pose_detection_contract.dart
//     └─ conditionally exports _io.dart  OR  _web.dart
//
//   plank_pose_detection_adapter_io.dart   imports contract only
//   plank_pose_detection_adapter_web.dart  imports contract only
// ---------------------------------------------------------------------------

/// Normalized rotation angle for input camera frames (degrees clockwise).
enum PlankImageRotation {
  rotation0deg,
  rotation90deg,
  rotation180deg,
  rotation270deg,
}

/// Supported camera buffer image formats.
enum PlankImageFormat {
  nv21,
  bgra8888,
  yuv420,
}

/// Normalized representation of an individual pose landmark extracted from
/// an on-device pose estimation engine.
class RawPoseLandmark {
  final int typeIndex;
  final double x;
  final double y;
  final double z;
  final double inFrameLikelihood;

  const RawPoseLandmark({
    required this.typeIndex,
    required this.x,
    required this.y,
    this.z = 0.0,
    required this.inFrameLikelihood,
  });
}

/// Abstract contract for pose detection engines.
///
/// Enables hermetic unit testing via [MockPoseDetectorAdapter] without
/// physical camera hardware, GPU delegates, or native C++ ML Kit binaries.
abstract class PlankPoseDetectorAdapter {
  /// Processes a single image buffer frame and returns detected body landmarks.
  Future<List<RawPoseLandmark>> detectPose({
    required Uint8List bytes,
    required int width,
    required int height,
    required PlankImageRotation rotation,
    required PlankImageFormat format,
    required int bytesPerRow,
  });

  /// Releases all native detector resources, memory buffers, and ML models.
  Future<void> close();
}
