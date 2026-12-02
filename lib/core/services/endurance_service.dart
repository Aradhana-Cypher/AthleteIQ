import 'dart:async';
import 'dart:math' as math;
import 'package:geolocator/geolocator.dart';
import '../utils/scoring_engine.dart';

/// Available physical endurance assessment protocols
enum EnduranceProtocolType {
  /// Forearm Plank Hold to loss of posture (core isometric endurance)
  plank,

  /// 12-Minute Cooper Run/Walk test (aerobic endurance & distance)
  cooper,
}

/// Data quality classification for endurance assessments
enum EnduranceDataQuality {
  /// GPS trajectory with >= 10 fixes, mean accuracy <= 15m, and plausible distance
  gpsVerified,

  /// Manual 400m track laps logged by athlete or coach
  manualTrackLaps,

  /// Timer-assisted manual hold without distance tracking (standard plank hold)
  manualTimer,

  /// GPS collected fixes but signal had poor accuracy or insufficient sample count
  unreliableGps,

  /// Attempt was stopped prematurely (< 180s for Cooper or < 15s for Plank)
  insufficientDuration,

  /// Location permissions were denied or location service was disabled
  permissionDenied,

  /// Sensors or location hardware unavailable
  unavailable,
}

/// Lightweight geographic fix point for endurance tracking
class EndurancePoint {
  final double latitude;
  final double longitude;
  final double accuracy; // Horizontal accuracy radius in meters
  final double speed; // Instantaneous velocity in m/s
  final DateTime timestamp;

  const EndurancePoint({
    required this.latitude,
    required this.longitude,
    required this.accuracy,
    this.speed = 0.0,
    required this.timestamp,
  });

  factory EndurancePoint.fromPosition(Position position) {
    return EndurancePoint(
      latitude: position.latitude,
      longitude: position.longitude,
      accuracy: position.accuracy,
      speed: position.speed,
      timestamp: position.timestamp,
    );
  }
}

/// Summary metrics computed at the conclusion of an endurance test
class EnduranceSummary {
  final EnduranceProtocolType protocol;
  final double durationSeconds;
  final double? distanceMeters;
  final int? lapCount;
  final double? averagePaceMinKm;
  final double? averageSpeedMs;
  final double? estimatedVo2Max;
  final int sampleCount;
  final double meanAccuracyMeters;
  final EnduranceDataQuality dataQuality;
  final String timingMethod;
  final String statusDescription;

  const EnduranceSummary({
    required this.protocol,
    required this.durationSeconds,
    this.distanceMeters,
    this.lapCount,
    this.averagePaceMinKm,
    this.averageSpeedMs,
    this.estimatedVo2Max,
    this.sampleCount = 0,
    this.meanAccuracyMeters = 0.0,
    required this.dataQuality,
    required this.timingMethod,
    required this.statusDescription,
  });

  /// Factory for unavailable or cancelled sessions
  factory EnduranceSummary.unavailable({
    EnduranceProtocolType protocol = EnduranceProtocolType.plank,
    double duration = 0.0,
    String reason = 'Endurance session unavailable',
  }) {
    return EnduranceSummary(
      protocol: protocol,
      durationSeconds: duration,
      dataQuality: EnduranceDataQuality.unavailable,
      timingMethod: protocol == EnduranceProtocolType.plank
          ? 'timer_assisted_manual_plank'
          : 'timer_assisted_cooper_12min',
      statusDescription: reason,
    );
  }

  bool get hasUsableDistance =>
      distanceMeters != null && distanceMeters! >= 400.0;
}

/// Service managing physical endurance protocols, GPS tracking, and lap counting
class EnduranceService {
  EnduranceProtocolType _protocol = EnduranceProtocolType.plank;
  bool _isCollecting = false;

  // GPS streams and subscriptions
  StreamSubscription<Position>? _positionSubscription;
  final List<EndurancePoint> _points = [];
  double _cumulativeGpsDistance = 0.0;

  // Track lap manual fallback
  int _lapCount = 0;
  double _manualTrackDistance = 0.0;

  // Status message
  String _statusMessage = 'Ready';
  EnduranceDataQuality _lastQuality = EnduranceDataQuality.manualTimer;

  bool get isCollecting => _isCollecting;
  EnduranceProtocolType get protocol => _protocol;
  int get sampleCount => _points.length;
  int get lapCount => _lapCount;
  String get statusMessage => _statusMessage;
  EnduranceDataQuality get lastQuality => _lastQuality;

  /// Current distance covered in meters (higher of GPS cumulative distance or manual track laps)
  double get currentDistanceMeters {
    final dist = math.max(_cumulativeGpsDistance, _manualTrackDistance);
    return double.parse(dist.toStringAsFixed(1));
  }

  /// Calculates great-circle Haversine distance in meters between two coordinates
  static double calculateHaversineDistance(
    double lat1,
    double lon1,
    double lat2,
    double lon2,
  ) {
    const earthRadius = 6371000.0; // meters
    final dLat = (lat2 - lat1) * math.pi / 180.0;
    final dLon = (lon2 - lon1) * math.pi / 180.0;
    final a = math.sin(dLat / 2) * math.sin(dLat / 2) +
        math.cos(lat1 * math.pi / 180.0) *
            math.cos(lat2 * math.pi / 180.0) *
            math.sin(dLon / 2) *
            math.sin(dLon / 2);
    final c = 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a));
    return earthRadius * c;
  }

  /// Begins a Forearm Plank Hold assessment session
  void startPlank() {
    cancel();
    _protocol = EnduranceProtocolType.plank;
    _isCollecting = true;
    _statusMessage = 'Plank hold active';
    _lastQuality = EnduranceDataQuality.manualTimer;
  }

  /// Begins a 12-Minute Cooper Aerobic Run/Walk assessment session
  Future<void> startCooper({Stream<Position>? customPositionStream}) async {
    cancel();
    _protocol = EnduranceProtocolType.cooper;
    _isCollecting = true;
    _statusMessage = 'Initializing distance tracking...';

    // If an injected stream is provided (e.g. in automated tests), subscribe directly
    if (customPositionStream != null) {
      _subscribeToStream(customPositionStream);
      _statusMessage = 'GPS tracking active (Injected)';
      return;
    }

    // Safely check device location capabilities inside runZonedGuarded
    runZonedGuarded(() async {
      try {
        final serviceEnabled = await Geolocator.isLocationServiceEnabled();
        if (!serviceEnabled) {
          _statusMessage = 'Location services disabled. Using track lap counter.';
          _lastQuality = EnduranceDataQuality.permissionDenied;
          return;
        }

        var permission = await Geolocator.checkPermission();
        if (permission == LocationPermission.denied) {
          permission = await Geolocator.requestPermission();
          if (permission == LocationPermission.denied) {
            _statusMessage = 'Location permission denied. Using track lap counter.';
            _lastQuality = EnduranceDataQuality.permissionDenied;
            return;
          }
        }

        if (permission == LocationPermission.deniedForever) {
          _statusMessage =
              'Location permission permanently denied. Using track lap counter.';
          _lastQuality = EnduranceDataQuality.permissionDenied;
          return;
        }

        const locationSettings = LocationSettings(
          accuracy: LocationAccuracy.high,
          distanceFilter: 2,
        );

        final stream = Geolocator.getPositionStream(
          locationSettings: locationSettings,
        );
        _subscribeToStream(stream);
        _statusMessage = 'Outdoor GPS tracking active';
      } catch (e) {
        _statusMessage = 'GPS unavailable on this platform. Using track lap counter.';
        _lastQuality = EnduranceDataQuality.unavailable;
      }
    }, (error, stack) {
      _statusMessage = 'GPS stream error. Using track lap counter.';
      _lastQuality = EnduranceDataQuality.unavailable;
    });
  }

  void _subscribeToStream(Stream<Position> stream) {
    _positionSubscription = stream.listen(
      (Position position) {
        if (!_isCollecting) return;

        // Filter fixes with poor horizontal accuracy (> 25m)
        if (position.accuracy > 25.0) return;

        final point = EndurancePoint.fromPosition(position);

        if (_points.isNotEmpty) {
          final lastPoint = _points.last;
          final delta = calculateHaversineDistance(
            lastPoint.latitude,
            lastPoint.longitude,
            point.latitude,
            point.longitude,
          );

          // Filter noise (< 0.8m stationary jitter) and wild jumps (> 150m between fixes)
          if (delta >= 0.8 && delta <= 150.0) {
            _cumulativeGpsDistance += delta;
          }
        }

        _points.add(point);
      },
      onError: (e) {
        _statusMessage = 'GPS signal interrupted. Track lap counter available.';
      },
      cancelOnError: false,
    );
  }

  /// Increments manual track lap count (default 400m per lap on standard track)
  void recordLap({double lapDistanceMeters = 400.0}) {
    if (!_isCollecting) return;
    _lapCount++;
    _manualTrackDistance += lapDistanceMeters;
    _statusMessage = 'Lap $_lapCount recorded ($currentDistanceMeters m)';
  }

  /// Concludes collection and produces an EnduranceSummary
  EnduranceSummary stopCollection({required double durationSeconds}) {
    _isCollecting = false;
    _positionSubscription?.cancel();
    _positionSubscription = null;

    if (_protocol == EnduranceProtocolType.plank) {
      final quality = durationSeconds < 15.0
          ? EnduranceDataQuality.insufficientDuration
          : EnduranceDataQuality.manualTimer;

      return EnduranceSummary(
        protocol: EnduranceProtocolType.plank,
        durationSeconds: durationSeconds,
        dataQuality: quality,
        timingMethod: 'timer_assisted_manual_plank',
        statusDescription: 'Standardized Forearm Plank Hold to loss of posture',
      );
    }

    // Cooper 12-Minute Protocol Summary
    final finalDistance = currentDistanceMeters;
    final pace = ScoringEngine.calculatePaceMinKm(finalDistance, durationSeconds);
    final speedMs = durationSeconds > 0
        ? double.parse((finalDistance / durationSeconds).toStringAsFixed(2))
        : 0.0;
    final vo2 = ScoringEngine.calculateCooperVo2Max(finalDistance);

    // Compute mean accuracy
    double meanAccuracy = 0.0;
    if (_points.isNotEmpty) {
      final totalAcc = _points.fold<double>(0.0, (acc, p) => acc + p.accuracy);
      meanAccuracy = double.parse((totalAcc / _points.length).toStringAsFixed(1));
    }

    // Determine data quality and timing method
    EnduranceDataQuality quality;
    String timingMethod;

    if (durationSeconds < 180.0 || finalDistance < 400.0) {
      quality = EnduranceDataQuality.insufficientDuration;
      timingMethod = 'incomplete_cooper_trial';
    } else if (_manualTrackDistance > 0 &&
        _manualTrackDistance >= _cumulativeGpsDistance) {
      quality = EnduranceDataQuality.manualTrackLaps;
      timingMethod = 'manual_track_cooper_12min';
    } else if (_points.length >= 10 && meanAccuracy <= 15.0) {
      quality = EnduranceDataQuality.gpsVerified;
      timingMethod = 'gps_assisted_cooper_12min';
    } else if (_points.isNotEmpty) {
      quality = EnduranceDataQuality.unreliableGps;
      timingMethod = 'gps_assisted_cooper_12min';
    } else {
      quality = EnduranceDataQuality.manualTimer;
      timingMethod = 'manual_track_cooper_12min';
    }

    _lastQuality = quality;

    return EnduranceSummary(
      protocol: EnduranceProtocolType.cooper,
      durationSeconds: durationSeconds,
      distanceMeters: finalDistance,
      lapCount: _lapCount > 0 ? _lapCount : null,
      averagePaceMinKm: pace,
      averageSpeedMs: speedMs,
      estimatedVo2Max: vo2,
      sampleCount: _points.length,
      meanAccuracyMeters: meanAccuracy,
      dataQuality: quality,
      timingMethod: timingMethod,
      statusDescription:
          '12-Minute Cooper Aerobic Run/Walk Protocol (${quality == EnduranceDataQuality.gpsVerified ? "GPS-Assisted" : "Track Laps"})',
    );
  }

  /// Cancels active collection and resets internal state
  void cancel() {
    _isCollecting = false;
    _positionSubscription?.cancel();
    _positionSubscription = null;
    _points.clear();
    _cumulativeGpsDistance = 0.0;
    _lapCount = 0;
    _manualTrackDistance = 0.0;
    _statusMessage = 'Ready';
  }

  /// Cleanly releases all resources
  void dispose() {
    cancel();
  }
}
