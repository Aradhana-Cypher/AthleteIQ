import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';

/// Data quality classification for GPS-assisted speed assessment
enum SpeedLocationDataQuality {
  /// Plausible 30m sprint trajectory: >= 3 samples, mean accuracy <= 8.0m, displacement 18m - 45m
  plausibleTrajectory,

  /// GPS collected data, but horizontal accuracy was poor (mean accuracy > 8.0m)
  unreliableSignal,

  /// Test completed, but fewer than 3 GPS fixes were recorded (due to 1Hz rate on short sprint)
  insufficientSamples,

  /// Net displacement was implausibly small (<10m, stationary) or implausibly large (>60m)
  implausibleDisplacement,

  /// User denied location permissions
  permissionDenied,

  /// User permanently denied location permissions in system settings
  permissionDeniedForever,

  /// Location hardware service was disabled by the user
  serviceDisabled,

  /// GPS stream unavailable or platform error encountered
  unavailable,

  /// Manual coach or runner timing was used without GPS tracking
  manualOnly,
}

/// A lightweight, platform-independent geographic fix point for sprint analysis
class SpeedLocationPoint {
  final double latitude;
  final double longitude;
  final double accuracy; // Horizontal accuracy radius in meters
  final double altitude;
  final double speed; // Speed in m/s
  final DateTime timestamp;

  const SpeedLocationPoint({
    required this.latitude,
    required this.longitude,
    required this.accuracy,
    this.altitude = 0.0,
    this.speed = 0.0,
    required this.timestamp,
  });

  factory SpeedLocationPoint.fromPosition(Position position) {
    return SpeedLocationPoint(
      latitude: position.latitude,
      longitude: position.longitude,
      accuracy: position.accuracy,
      altitude: position.altitude,
      speed: position.speed,
      timestamp: position.timestamp,
    );
  }
}

/// Structured summary statistics for GPS-assisted 30m sprint trajectory
class SpeedLocationSummary {
  /// Total GPS fixes recorded during the active sprint interval
  final int sampleCount;

  /// Duration of active GPS collection in seconds
  final double durationSeconds;

  /// Net straight-line displacement from first to last valid GPS fix (in meters)
  /// Formula: \text{distanceBetween}(p_{\text{start}}, p_{\text{end}})
  final double netDisplacementMeters;

  /// Total cumulative path distance along recorded waypoints (in meters)
  final double pathDistanceMeters;

  /// Mean horizontal accuracy radius across recorded fixes (in meters)
  final double meanAccuracyMeters;

  /// Average GPS velocity over the displacement vector (in m/s)
  /// Formula: v_{\text{avg}} = \frac{d_{\text{net}}}{\Delta t}
  final double averageGpsSpeedMs;

  /// Peak instantaneous speed reported by GPS receiver (in m/s)
  final double maxInstantSpeedMs;

  /// Evaluated data-quality classification
  final SpeedLocationDataQuality dataQuality;

  /// Standardized timing method identifier
  final String timingMethod;

  /// Transparent human-readable protocol label
  final String statusDescription;

  const SpeedLocationSummary({
    required this.sampleCount,
    required this.durationSeconds,
    required this.netDisplacementMeters,
    required this.pathDistanceMeters,
    required this.meanAccuracyMeters,
    required this.averageGpsSpeedMs,
    required this.maxInstantSpeedMs,
    required this.dataQuality,
    required this.timingMethod,
    required this.statusDescription,
  });

  /// Factory for empty, unavailable, or failed GPS collection
  factory SpeedLocationSummary.unavailable({
    SpeedLocationDataQuality quality = SpeedLocationDataQuality.unavailable,
    String reason = 'GPS unavailable or location service disabled',
    double duration = 0.0,
    String timingMethod = 'runner_self_timed_30m',
  }) {
    return SpeedLocationSummary(
      sampleCount: 0,
      durationSeconds: duration,
      netDisplacementMeters: 0.0,
      pathDistanceMeters: 0.0,
      meanAccuracyMeters: 0.0,
      averageGpsSpeedMs: 0.0,
      maxInstantSpeedMs: 0.0,
      dataQuality: quality,
      timingMethod: timingMethod,
      statusDescription: reason,
    );
  }

  /// Whether GPS data meets criteria to serve as a supplementary motion indicator
  bool get hasUsableGpsData =>
      dataQuality == SpeedLocationDataQuality.plausibleTrajectory;

  Map<String, dynamic> toMap() {
    return {
      'sampleCount': sampleCount,
      'durationSeconds': durationSeconds,
      'netDisplacementMeters': netDisplacementMeters,
      'pathDistanceMeters': pathDistanceMeters,
      'meanAccuracyMeters': meanAccuracyMeters,
      'averageGpsSpeedMs': averageGpsSpeedMs,
      'maxInstantSpeedMs': maxInstantSpeedMs,
      'dataQuality': dataQuality.name,
      'timingMethod': timingMethod,
      'statusDescription': statusDescription,
    };
  }
}

/// Service managing device GPS location streams for the 30-meter sprint assessment.
///
/// Ensures clean lifecycle management, stream cancellation, error tolerance,
/// and support for injected test streams.
class SpeedLocationService {
  final Stream<Position>? _injectedPositionStream;
  StreamSubscription<Position>? _positionSubscription;

  final List<SpeedLocationPoint> _points = [];
  DateTime? _collectionStartTime;
  DateTime? _collectionStopTime;
  bool _isCollecting = false;
  bool _hasEncounteredError = false;
  String? _lastErrorMessage;
  SpeedAutoCompletionDetector? _autoCompletionDetector;
  double Function()? _elapsedSecondsProvider;

  SpeedLocationService({
    Stream<Position>? customPositionStream,
  }) : _injectedPositionStream = customPositionStream;

  bool get isCollecting => _isCollecting;
  int get sampleCount => _points.length;
  bool get hasEncounteredError => _hasEncounteredError;
  SpeedAutoCompletionDetector? get autoCompletionDetector =>
      _autoCompletionDetector;

  /// Verifies location services and requests runtime permission where needed
  static Future<LocationPermissionStatus> verifyPermissions() async {
    try {
      final serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) {
        return LocationPermissionStatus.serviceDisabled;
      }

      LocationPermission permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
        if (permission == LocationPermission.denied) {
          return LocationPermissionStatus.denied;
        }
      }

      if (permission == LocationPermission.deniedForever) {
        return LocationPermissionStatus.deniedForever;
      }

      return LocationPermissionStatus.granted;
    } catch (e) {
      debugPrint('[SpeedLocationService] Permission check error: $e');
      return LocationPermissionStatus.error;
    }
  }

  /// Starts listening to device GPS fixes. Resets all buffers from any previous attempts.
  /// When [enableAutoCompletion30m] is true, initializes a [SpeedAutoCompletionDetector]
  /// that tracks cumulative GPS path distance and triggers [onAutoCompleted] once 30m is reached.
  Future<void> startCollection({
    bool enableAutoCompletion30m = false,
    void Function()? onAutoCompleted,
    double Function()? elapsedSecondsProvider,
  }) async {
    cancel();

    _collectionStartTime = DateTime.now();
    _collectionStopTime = null;
    _isCollecting = true;
    _hasEncounteredError = false;
    _lastErrorMessage = null;
    _points.clear();
    _elapsedSecondsProvider = elapsedSecondsProvider;

    if (enableAutoCompletion30m) {
      _autoCompletionDetector = SpeedAutoCompletionDetector(
        onCompleted: onAutoCompleted,
      );
    } else {
      _autoCompletionDetector = null;
    }

    runZonedGuarded(() {
      try {
        final positionStream = _injectedPositionStream ??
            Geolocator.getPositionStream(
              locationSettings: const LocationSettings(
                accuracy: LocationAccuracy.bestForNavigation,
                distanceFilter: 0,
              ),
            );

        _positionSubscription = positionStream.listen(
          (pos) {
            if (!_isCollecting) return;
            final point = SpeedLocationPoint.fromPosition(pos);
            _points.add(point);

            if (_autoCompletionDetector != null &&
                !_autoCompletionDetector!.isCompleted) {
              final elapsed = _elapsedSecondsProvider != null
                  ? _elapsedSecondsProvider!()
                  : (_collectionStartTime != null
                      ? DateTime.now()
                              .difference(_collectionStartTime!)
                              .inMilliseconds /
                          1000.0
                      : 0.0);
              _autoCompletionDetector!.processFix(point, elapsedSeconds: elapsed);
            }
          },
          onError: (err) {
            debugPrint('[SpeedLocationService] Position stream error: $err');
            _hasEncounteredError = true;
            _lastErrorMessage = err.toString();
          },
          cancelOnError: false,
        );
      } catch (e) {
        debugPrint('[SpeedLocationService] Stream subscription failed: $e');
        _hasEncounteredError = true;
        _lastErrorMessage = e.toString();
      }
    }, (error, stack) {
      debugPrint('[SpeedLocationService] Async location initialization error: $error');
      _hasEncounteredError = true;
      _lastErrorMessage = error.toString();
    });
  }

  /// Stops collection, cancels subscriptions, and computes defensible summary statistics.
  SpeedLocationSummary stopCollection({
    required double durationSeconds,
    String targetDistance = '30m',
  }) {
    _collectionStopTime = DateTime.now();
    _isCollecting = false;

    _positionSubscription?.cancel();
    _positionSubscription = null;
    _autoCompletionDetector?.markCompleted();

    final resolvedDuration = durationSeconds > 0
        ? durationSeconds
        : (_collectionStartTime != null && _collectionStopTime != null
            ? _collectionStopTime!
                    .difference(_collectionStartTime!)
                    .inMilliseconds /
                1000.0
            : 0.0);

    return computeSummary(
      points: List.unmodifiable(_points),
      durationSeconds: resolvedDuration,
      hasError: _hasEncounteredError,
      errorMessage: _lastErrorMessage,
      targetDistance: targetDistance,
    );
  }

  /// Cancels subscriptions and clears all attempt-specific buffers without returning a summary.
  void cancel() {
    _isCollecting = false;
    _positionSubscription?.cancel();
    _positionSubscription = null;
    _points.clear();
    _collectionStartTime = null;
    _collectionStopTime = null;
    _hasEncounteredError = false;
    _lastErrorMessage = null;
    _autoCompletionDetector?.markCompleted();
    _autoCompletionDetector = null;
    _elapsedSecondsProvider = null;
  }

  /// Disposes of any resources held by the service
  void dispose() {
    cancel();
  }

  /// Pure mathematical computation of GPS summary metrics.
  /// Decoupled from hardware for thorough unit testing with synthetic locations.
  static SpeedLocationSummary computeSummary({
    required List<SpeedLocationPoint> points,
    required double durationSeconds,
    bool hasError = false,
    String? errorMessage,
    String targetDistance = '30m',
  }) {
    final is400m = targetDistance == '400m';

    if (points.isEmpty) {
      return SpeedLocationSummary.unavailable(
        quality: hasError
            ? SpeedLocationDataQuality.unavailable
            : SpeedLocationDataQuality.insufficientSamples,
        reason: hasError
            ? 'GPS stream failed: ${errorMessage ?? "Unknown error"}'
            : 'No GPS position fixes captured during the sprint window',
        duration: durationSeconds,
        timingMethod: is400m
            ? 'runner_self_timed_400m'
            : 'runner_self_timed_30m',
      );
    }

    final n = points.length;

    // 1. Accuracy Statistics
    final totalAccuracy = points.fold<double>(0.0, (sum, p) => sum + p.accuracy);
    final meanAccuracy = totalAccuracy / n;

    // 2. Straight-line Net Displacement (start to end)
    final firstPoint = points.first;
    final lastPoint = points.last;
    final netDisplacement = calculateHaversineDistance(
      firstPoint.latitude,
      firstPoint.longitude,
      lastPoint.latitude,
      lastPoint.longitude,
    );

    double maxSpeed = 0.0;
    for (final p in points) {
      if (p.speed > maxSpeed) {
        maxSpeed = p.speed;
      }
    }

    if (is400m) {
      // 400m Track Cumulative Path Distance with multi-stage quality filtering:
      // 1. Accuracy Filter: reject points with horizontal accuracy > 15.0m.
      // 2. Sensor Speed Filter: reject fixes reporting speed > 14.0 m/s (exceeds human sprint physics).
      // 3. Timestamp Validation: reject non-positive intervals (delta t <= 0).
      // 4. Movement Plausibility: reject segment speed > 14.0 m/s (implausible displacement per second).
      // 5. Jitter Filter: ignore micro-drift (< 1.0m) to prevent stationary distance inflation.
      // 6. Jump Filter & Anchor Reset: reject segment jumps > 25.0m.
      //    Anchor-reset strategy: if an isolated jump is rejected, the fix is preserved
      //    as an unconfirmed relocation candidate. If the subsequent fix moves plausibly
      //    from that candidate (1-25m, <= 14 m/s), the anchor resets to the new location
      //    without accumulating the jump gap. If the subsequent fix is valid relative to
      //    the prior anchor (an isolated spike), the spike is discarded and the original track continues.
      // 7. Metrics Integrity: accepted sample count, mean accuracy, and max GPS speed
      //    are calculated strictly from accepted fixes.
      // 8. Density Threshold: requires at least 20 accepted fixes (minAcceptedFixes400m).
      //    Since segment jumps are capped at 25m, covering >= 360m requires at least
      //    16 fixes mathematically. 20 fixes ensures <= 21m average waypoint spacing,
      //    sufficient to reconstruct both 115m semicircular curves without chord truncation.

      const minAcceptedFixes400m = 20;
      const maxPlausibleSprintSpeedMs = 14.0; // 50.4 km/h (sprint limit + GPS noise allowance)

      final acceptedFixes = <SpeedLocationPoint>[];
      double cumulativeDistance = 0.0;
      SpeedLocationPoint? lastValidPoint;
      SpeedLocationPoint? jumpCandidate;

      for (final p in points) {
        // 1. Horizontal accuracy filter (reject noisy fixes)
        if (p.accuracy > 15.0) continue;

        // 2. Maximum instantaneous sensor speed check
        if (p.speed > maxPlausibleSprintSpeedMs) continue;

        if (lastValidPoint == null) {
          lastValidPoint = p;
          acceptedFixes.add(p);
          continue;
        }

        // 3. Timestamp interval validation relative to current anchor
        final deltaSeconds =
            p.timestamp.difference(lastValidPoint.timestamp).inMilliseconds /
                1000.0;

        // Reject non-positive intervals (timestamps going backwards or duplicate)
        if (deltaSeconds <= 0) continue;

        final deltaDistance = calculateHaversineDistance(
          lastValidPoint.latitude,
          lastValidPoint.longitude,
          p.latitude,
          p.longitude,
        );

        final segmentSpeed = deltaDistance / deltaSeconds;

        // 4. Plausible movement from current anchor
        if (deltaDistance <= 25.0 && segmentSpeed <= maxPlausibleSprintSpeedMs) {
          // Jitter filter: require >= 1.0m to accumulate movement
          if (deltaDistance >= 1.0) {
            cumulativeDistance += deltaDistance;
            lastValidPoint = p;
            acceptedFixes.add(p);
            jumpCandidate = null; // Clear pending jump candidate
          }
          // Micro-drift (< 1.0m): ignore from accumulation
          continue;
        }

        // 5. Jump Rejection & Anchor Reset Check
        // The fix is implausible (>25m or >14 m/s) relative to lastValidPoint.
        // Check if it forms plausible movement from a previous jump candidate.
        if (jumpCandidate != null) {
          final jumpDeltaSeconds =
              p.timestamp.difference(jumpCandidate.timestamp).inMilliseconds /
                  1000.0;
          if (jumpDeltaSeconds > 0) {
            final jumpDeltaDistance = calculateHaversineDistance(
              jumpCandidate.latitude,
              jumpCandidate.longitude,
              p.latitude,
              p.longitude,
            );
            final jumpSpeed = jumpDeltaDistance / jumpDeltaSeconds;
            if (jumpDeltaDistance >= 1.0 &&
                jumpDeltaDistance <= 25.0 &&
                jumpSpeed <= maxPlausibleSprintSpeedMs) {
              // Anchor reset: two consecutive fixes confirm relocation.
              // Resume tracking from the new cluster without adding the jump distance.
              acceptedFixes.add(jumpCandidate);
              cumulativeDistance += jumpDeltaDistance;
              lastValidPoint = p;
              acceptedFixes.add(p);
              jumpCandidate = null;
              continue;
            }
          }
        }

        // Retain as unconfirmed jump candidate
        jumpCandidate = p;
      }

      final acceptedCount = acceptedFixes.length;
      final meanAccuracyAccepted = acceptedCount > 0
          ? acceptedFixes.fold<double>(0.0, (sum, p) => sum + p.accuracy) /
              acceptedCount
          : 0.0;

      final netDisplacement = acceptedCount >= 2
          ? calculateHaversineDistance(
              acceptedFixes.first.latitude,
              acceptedFixes.first.longitude,
              acceptedFixes.last.latitude,
              acceptedFixes.last.longitude,
            )
          : 0.0;

      double maxSpeedAccepted = 0.0;
      for (final p in acceptedFixes) {
        if (p.speed > maxSpeedAccepted) {
          maxSpeedAccepted = p.speed;
        }
      }

      final avgSpeed = durationSeconds > 0
          ? cumulativeDistance / durationSeconds
          : 0.0;

      SpeedLocationDataQuality quality;
      String timingMethod;
      String statusDesc;

      if (acceptedCount == 0) {
        final hadPoorAccuracy = points.any((p) => p.accuracy > 15.0);
        quality = hadPoorAccuracy
            ? SpeedLocationDataQuality.unreliableSignal
            : SpeedLocationDataQuality.insufficientSamples;
        timingMethod = 'runner_self_timed_400m';
        statusDesc = hadPoorAccuracy
            ? 'All GPS fixes had poor horizontal accuracy (>15m). Fallback to Manual Timer-Assisted.'
            : 'No usable GPS fixes accepted. Fallback to Manual Timer-Assisted.';
      } else if (acceptedCount < minAcceptedFixes400m) {
        quality = SpeedLocationDataQuality.insufficientSamples;
        timingMethod = 'runner_self_timed_400m';
        statusDesc =
            'Insufficient accepted GPS fixes ($acceptedCount fixes, min $minAcceptedFixes400m required). Recorded as Manual Timer-Assisted.';
      } else if (meanAccuracyAccepted > 15.0) {
        quality = SpeedLocationDataQuality.unreliableSignal;
        timingMethod = 'runner_self_timed_400m';
        statusDesc =
            'GPS horizontal accuracy was poor (mean ±${meanAccuracyAccepted.toStringAsFixed(1)}m). Fallback to Manual Timer-Assisted.';
      } else if (cumulativeDistance < 360.0 || cumulativeDistance > 460.0) {
        quality = SpeedLocationDataQuality.implausibleDisplacement;
        timingMethod = 'runner_self_timed_400m';
        statusDesc =
            'GPS 400m path distance (${cumulativeDistance.toStringAsFixed(1)}m) outside plausible range (360-460m). Fallback to Manual Timer-Assisted.';
      } else if (durationSeconds < 42.0 || durationSeconds > 180.0) {
        quality = SpeedLocationDataQuality.implausibleDisplacement;
        timingMethod = 'runner_self_timed_400m';
        statusDesc =
            'Sprint duration (${durationSeconds.toStringAsFixed(1)}s) outside plausible 400m range (42-180s). Fallback to Manual Timer-Assisted.';
      } else {
        quality = SpeedLocationDataQuality.plausibleTrajectory;
        timingMethod = 'gps_assisted_runner_400m';
        statusDesc =
            'GPS-Assisted 400m Track Trajectory recorded (${cumulativeDistance.toStringAsFixed(1)}m path distance, $acceptedCount fixes, ±${meanAccuracyAccepted.toStringAsFixed(1)}m accuracy).';
      }

      return SpeedLocationSummary(
        sampleCount: acceptedCount,
        durationSeconds: double.parse(durationSeconds.toStringAsFixed(2)),
        netDisplacementMeters: double.parse(netDisplacement.toStringAsFixed(1)),
        pathDistanceMeters: double.parse(cumulativeDistance.toStringAsFixed(1)),
        meanAccuracyMeters: double.parse(meanAccuracyAccepted.toStringAsFixed(1)),
        averageGpsSpeedMs: double.parse(avgSpeed.toStringAsFixed(2)),
        maxInstantSpeedMs: double.parse(maxSpeedAccepted.toStringAsFixed(2)),
        dataQuality: quality,
        timingMethod: timingMethod,
        statusDescription: statusDesc,
      );
    }

    // Default 30m Straight-Line Sprint calculation (Existing logic preserved exactly)
    double pathDistance = 0.0;
    for (int i = 0; i < n; i++) {
      if (i > 0) {
        pathDistance += calculateHaversineDistance(
          points[i - 1].latitude,
          points[i - 1].longitude,
          points[i].latitude,
          points[i].longitude,
        );
      }
    }

    final avgSpeed = durationSeconds > 0 ? netDisplacement / durationSeconds : 0.0;

    SpeedLocationDataQuality quality;
    String timingMethod;
    String statusDesc;

    if (n < 3) {
      quality = SpeedLocationDataQuality.insufficientSamples;
      timingMethod = 'runner_self_timed_30m';
      statusDesc =
          'Insufficient GPS fixes ($n fixes in ${durationSeconds.toStringAsFixed(1)}s). Recorded as Manual Timer-Assisted.';
    } else if (meanAccuracy > 8.0) {
      quality = SpeedLocationDataQuality.unreliableSignal;
      timingMethod = 'runner_self_timed_30m';
      statusDesc =
          'GPS horizontal accuracy was poor (mean ±${meanAccuracy.toStringAsFixed(1)}m). Fallback to Manual Timer-Assisted.';
    } else if (netDisplacement < 10.0 || netDisplacement > 60.0) {
      quality = SpeedLocationDataQuality.implausibleDisplacement;
      timingMethod = 'runner_self_timed_30m';
      statusDesc =
          'GPS displacement (${netDisplacement.toStringAsFixed(1)}m) is implausible for a 30m sprint. Fallback to Manual Timer-Assisted.';
    } else {
      quality = SpeedLocationDataQuality.plausibleTrajectory;
      timingMethod = 'gps_assisted_runner_30m';
      statusDesc =
          'GPS-Assisted Sprint Trajectory recorded (${netDisplacement.toStringAsFixed(1)}m displacement, $n fixes, ±${meanAccuracy.toStringAsFixed(1)}m accuracy).';
    }

    return SpeedLocationSummary(
      sampleCount: n,
      durationSeconds: double.parse(durationSeconds.toStringAsFixed(2)),
      netDisplacementMeters: double.parse(netDisplacement.toStringAsFixed(1)),
      pathDistanceMeters: double.parse(pathDistance.toStringAsFixed(1)),
      meanAccuracyMeters: double.parse(meanAccuracy.toStringAsFixed(1)),
      averageGpsSpeedMs: double.parse(avgSpeed.toStringAsFixed(2)),
      maxInstantSpeedMs: double.parse(maxSpeed.toStringAsFixed(2)),
      dataQuality: quality,
      timingMethod: timingMethod,
      statusDescription: statusDesc,
    );
  }

  /// Calculates the great-circle distance between two GPS coordinates using the Haversine formula
  static double calculateHaversineDistance(
    double lat1,
    double lon1,
    double lat2,
    double lon2,
  ) {
    const earthRadiusMeters = 6371000.0;
    final dLat = _degreesToRadians(lat2 - lat1);
    final dLon = _degreesToRadians(lon2 - lon1);

    final a = math.sin(dLat / 2) * math.sin(dLat / 2) +
        math.cos(_degreesToRadians(lat1)) *
            math.cos(_degreesToRadians(lat2)) *
            math.sin(dLon / 2) *
            math.sin(dLon / 2);

    final c = 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a));
    return earthRadiusMeters * c;
  }

  static double _degreesToRadians(double degrees) {
    return degrees * (math.pi / 180.0);
  }
}

/// Status enumeration for location permission checks
enum LocationPermissionStatus {
  granted,
  denied,
  deniedForever,
  serviceDisabled,
  error,
}

/// Handles real-time detection of 30m sprint completion from cumulative GPS path distance.
///
/// Rules:
/// 1. Target: cumulative path distance reaches or exceeds [targetDistanceMeters] (30.0m).
/// 2. Accuracy threshold: horizontal accuracy must be <= [maxAccuracyMeters] (5.0m).
/// 3. Consecutive qualification: requires at least [requiredConsecutiveUpdates] (2)
///    consecutive qualifying GPS updates indicating cumulative path distance >= 30m.
/// 4. Time guard: minimum elapsed time of [minElapsedSeconds] (2.8s) before completion can trigger.
/// 5. Jitter protection: consecutive displacement < 0.5m does not accumulate.
/// 6. Jump protection: consecutive displacement > 25.0m is rejected as a GPS jump.
/// 7. Atomic completion guard: triggers completion callback at most once.
class SpeedAutoCompletionDetector {
  final double targetDistanceMeters;
  final double maxAccuracyMeters;
  final double minElapsedSeconds;
  final int requiredConsecutiveUpdates;
  final void Function()? onCompleted;

  double _cumulativePathDistance = 0.0;
  SpeedLocationPoint? _lastQualifyingPoint;
  int _consecutiveThresholdUpdates = 0;
  bool _isCompleted = false;

  SpeedAutoCompletionDetector({
    this.targetDistanceMeters = 30.0,
    this.maxAccuracyMeters = 5.0,
    this.minElapsedSeconds = 2.8,
    this.requiredConsecutiveUpdates = 2,
    this.onCompleted,
  });

  double get cumulativePathDistance => _cumulativePathDistance;
  int get consecutiveThresholdUpdates => _consecutiveThresholdUpdates;
  bool get isCompleted => _isCompleted;
  SpeedLocationPoint? get lastQualifyingPoint => _lastQualifyingPoint;

  /// Resets detector state for a new sprint attempt.
  void reset() {
    _cumulativePathDistance = 0.0;
    _lastQualifyingPoint = null;
    _consecutiveThresholdUpdates = 0;
    _isCompleted = false;
  }

  /// Manually marks completion to prevent future automatic triggers (e.g. on manual stop).
  void markCompleted() {
    _isCompleted = true;
  }

  /// Processes an incoming GPS fix and returns true if this fix triggered completion.
  bool processFix(SpeedLocationPoint fix, {required double elapsedSeconds}) {
    if (_isCompleted) return false;

    // 1. Accuracy guard: only consider fixes with horizontal accuracy <= 5m
    if (fix.accuracy > maxAccuracyMeters) {
      // Non-qualifying fix breaks consecutive threshold updates
      _consecutiveThresholdUpdates = 0;
      return false;
    }

    if (_lastQualifyingPoint == null) {
      _lastQualifyingPoint = fix;
      return false;
    }

    final delta = SpeedLocationService.calculateHaversineDistance(
      _lastQualifyingPoint!.latitude,
      _lastQualifyingPoint!.longitude,
      fix.latitude,
      fix.longitude,
    );

    // 2. Jump protection: reject unrealistic jumps > 25m
    if (delta > 25.0) {
      _consecutiveThresholdUpdates = 0;
      return false;
    }

    // 3. Jitter filter: require >= 0.5m movement to accumulate path distance
    if (delta >= 0.5) {
      _cumulativePathDistance += delta;
      _lastQualifyingPoint = fix;
    }

    // 4. Check if target distance is reached and elapsed time guard is satisfied
    if (_cumulativePathDistance >= targetDistanceMeters &&
        elapsedSeconds >= minElapsedSeconds) {
      _consecutiveThresholdUpdates++;
      if (_consecutiveThresholdUpdates >= requiredConsecutiveUpdates) {
        _isCompleted = true;
        onCompleted?.call();
        return true;
      }
    } else {
      _consecutiveThresholdUpdates = 0;
    }

    return false;
  }
}
