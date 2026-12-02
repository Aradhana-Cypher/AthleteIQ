import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:sensors_plus/sensors_plus.dart';

/// Data quality classification for sensor-assisted agility assessment
enum AgilityDataQuality {
  /// Both accelerometer and gyroscope collected sufficient samples (>= 20 samples over >= 3.5s)
  verified,

  /// Accelerometer data was collected, but gyroscope stream was unavailable or empty
  accelerometerOnly,

  /// Test completed, but fewer than 20 samples were collected (sampling rate too low or interrupted)
  insufficientSamples,

  /// Sensor streams were completely unavailable (e.g. desktop/web or platform error)
  unavailable,

  /// Manual test was conducted without sensors
  manualOnly,
}

/// Structured summary statistics for smartphone IMU sensor agility assessment
class AgilitySensorSummary {
  /// Total accelerometer samples recorded during the active shuttle interval
  final int sampleCount;

  /// Duration of active sensor collection in seconds
  final double durationSeconds;

  /// Peak instantaneous angular velocity magnitude recorded during cuts/turns (in rad/s)
  /// Formula: \max_j \sqrt{\omega_{x,j}^2 + \omega_{y,j}^2 + \omega_{z,j}^2}
  final double peakTurnVelocity;

  /// Root-mean-square angular velocity (in rad/s), quantifying rotational dynamism
  /// Formula: \text{RMS}_\omega = \sqrt{\frac{1}{M} \sum_{j=1}^M \omega_{\text{mag},j}^2}
  final double rmsTurnVelocity;

  /// Mean angular velocity magnitude (in rad/s)
  final double meanTurnVelocity;

  /// Peak dynamic acceleration variation from gravity baseline during plant/drive phases (in m/s^2)
  /// Formula: \max_i |a_{\text{mag},i} - \bar{a}_{\text{mag}}|
  final double peakDynamicAccel;

  /// Root-mean-square dynamic acceleration intensity (in m/s^2)
  /// Formula: \text{RMS}_{\Delta a} = \sqrt{\frac{1}{N} \sum_{i=1}^N (a_{\text{mag},i} - \bar{a}_{\text{mag}})^2}
  final double rmsDynamicAccel;

  /// Evaluated data-quality classification
  final AgilityDataQuality dataQuality;

  /// Standardized timing method identifier
  final String timingMethod;

  /// Transparent human-readable protocol label
  final String statusDescription;

  const AgilitySensorSummary({
    required this.sampleCount,
    required this.durationSeconds,
    required this.peakTurnVelocity,
    required this.rmsTurnVelocity,
    required this.meanTurnVelocity,
    required this.peakDynamicAccel,
    required this.rmsDynamicAccel,
    required this.dataQuality,
    required this.timingMethod,
    required this.statusDescription,
  });

  /// Factory for empty, unavailable, or failed sensor collection
  factory AgilitySensorSummary.unavailable({
    AgilityDataQuality quality = AgilityDataQuality.unavailable,
    String reason = 'Sensors unavailable on this platform or device',
    double duration = 0.0,
  }) {
    return AgilitySensorSummary(
      sampleCount: 0,
      durationSeconds: duration,
      peakTurnVelocity: 0.0,
      rmsTurnVelocity: 0.0,
      meanTurnVelocity: 0.0,
      peakDynamicAccel: 0.0,
      rmsDynamicAccel: 0.0,
      dataQuality: quality,
      timingMethod: 'timer_assisted_5_10_5_shuttle',
      statusDescription: reason,
    );
  }

  /// Whether sufficient sensor data was collected to substantiate a sensor-assisted label
  bool get hasUsableSensorData =>
      dataQuality == AgilityDataQuality.verified ||
      dataQuality == AgilityDataQuality.accelerometerOnly;

  Map<String, dynamic> toMap() {
    return {
      'sampleCount': sampleCount,
      'durationSeconds': durationSeconds,
      'peakTurnVelocity': peakTurnVelocity,
      'rmsTurnVelocity': rmsTurnVelocity,
      'meanTurnVelocity': meanTurnVelocity,
      'peakDynamicAccel': peakDynamicAccel,
      'rmsDynamicAccel': rmsDynamicAccel,
      'dataQuality': dataQuality.name,
      'timingMethod': timingMethod,
      'statusDescription': statusDescription,
    };
  }
}

/// Service managing device accelerometer and gyroscope subscriptions for the
/// 5-10-5 Pro Agility Shuttle assessment.
///
/// Ensures clean lifecycle management, stream cancellation, error tolerance,
/// and support for injected test streams.
class AgilitySensorService {
  final Stream<AccelerometerEvent>? _injectedAccelStream;
  final Stream<GyroscopeEvent>? _injectedGyroStream;

  StreamSubscription<AccelerometerEvent>? _accelSubscription;
  StreamSubscription<GyroscopeEvent>? _gyroSubscription;

  final List<double> _accelMagnitudes = [];
  final List<double> _gyroMagnitudes = [];

  DateTime? _collectionStartTime;
  DateTime? _collectionStopTime;
  bool _isCollecting = false;
  bool _hasEncounteredError = false;
  String? _lastErrorMessage;

  AgilitySensorService({
    Stream<AccelerometerEvent>? customAccelStream,
    Stream<GyroscopeEvent>? customGyroStream,
  })  : _injectedAccelStream = customAccelStream,
        _injectedGyroStream = customGyroStream;

  bool get isCollecting => _isCollecting;
  int get sampleCount => _accelMagnitudes.length;
  bool get hasEncounteredError => _hasEncounteredError;

  /// Starts listening to device sensors. Resets all buffers from any previous attempts.
  void startCollection() {
    cancel();

    _collectionStartTime = DateTime.now();
    _collectionStopTime = null;
    _isCollecting = true;
    _hasEncounteredError = false;
    _lastErrorMessage = null;
    _accelMagnitudes.clear();
    _gyroMagnitudes.clear();

    runZonedGuarded(() {
      try {
        final accelStream =
            _injectedAccelStream ?? accelerometerEventStream();
        _accelSubscription = accelStream.listen(
          (event) {
            if (!_isCollecting) return;
            final mag = math.sqrt(
              event.x * event.x + event.y * event.y + event.z * event.z,
            );
            _accelMagnitudes.add(mag);
          },
          onError: (err) {
            debugPrint('[AgilitySensorService] Accelerometer stream error: $err');
            _hasEncounteredError = true;
            _lastErrorMessage = err.toString();
          },
          cancelOnError: false,
        );
      } catch (e) {
        debugPrint('[AgilitySensorService] Accelerometer subscription failed: $e');
        _hasEncounteredError = true;
        _lastErrorMessage = e.toString();
      }

      try {
        final gyroStream = _injectedGyroStream ?? gyroscopeEventStream();
        _gyroSubscription = gyroStream.listen(
          (event) {
            if (!_isCollecting) return;
            final mag = math.sqrt(
              event.x * event.x + event.y * event.y + event.z * event.z,
            );
            _gyroMagnitudes.add(mag);
          },
          onError: (err) {
            debugPrint('[AgilitySensorService] Gyroscope stream error: $err');
          },
          cancelOnError: false,
        );
      } catch (e) {
        debugPrint('[AgilitySensorService] Gyroscope subscription failed: $e');
      }
    }, (error, stack) {
      debugPrint('[AgilitySensorService] Async sensor initialization error: $error');
      _hasEncounteredError = true;
      _lastErrorMessage = error.toString();
    });
  }

  /// Stops collection, cancels sensor subscriptions, and computes defensible summary statistics.
  AgilitySensorSummary stopCollection({required double durationSeconds}) {
    _collectionStopTime = DateTime.now();
    _isCollecting = false;

    _accelSubscription?.cancel();
    _accelSubscription = null;
    _gyroSubscription?.cancel();
    _gyroSubscription = null;

    final resolvedDuration = durationSeconds > 0
        ? durationSeconds
        : (_collectionStartTime != null && _collectionStopTime != null
            ? _collectionStopTime!
                    .difference(_collectionStartTime!)
                    .inMilliseconds /
                1000.0
            : 0.0);

    return computeSummary(
      accelMagnitudes: List.unmodifiable(_accelMagnitudes),
      gyroMagnitudes: List.unmodifiable(_gyroMagnitudes),
      durationSeconds: resolvedDuration,
      hasError: _hasEncounteredError,
      errorMessage: _lastErrorMessage,
    );
  }

  /// Cancels subscriptions and clears all attempt-specific buffers without returning a summary.
  void cancel() {
    _isCollecting = false;
    _accelSubscription?.cancel();
    _accelSubscription = null;
    _gyroSubscription?.cancel();
    _gyroSubscription = null;
    _accelMagnitudes.clear();
    _gyroMagnitudes.clear();
    _collectionStartTime = null;
    _collectionStopTime = null;
    _hasEncounteredError = false;
    _lastErrorMessage = null;
  }

  /// Disposes of any resources held by the service
  void dispose() {
    cancel();
  }

  /// Pure mathematical computation of agility summary metrics.
  /// Decoupled from hardware so it can be thoroughly tested with synthetic/mock data.
  static AgilitySensorSummary computeSummary({
    required List<double> accelMagnitudes,
    required List<double> gyroMagnitudes,
    required double durationSeconds,
    bool hasError = false,
    String? errorMessage,
  }) {
    if (accelMagnitudes.isEmpty) {
      return AgilitySensorSummary.unavailable(
        quality: AgilityDataQuality.unavailable,
        reason: hasError
            ? 'Sensor stream failed: ${errorMessage ?? "Unknown error"}'
            : 'No sensor samples were captured during the agility test window',
        duration: durationSeconds,
      );
    }

    final n = accelMagnitudes.length;

    // 1. Dynamic Acceleration (Gravity Baseline Subtraction)
    final sumAccel = accelMagnitudes.reduce((a, b) => a + b);
    final meanGravity = sumAccel / n;

    double sumSquaredDynamic = 0.0;
    double peakDynamic = 0.0;

    for (final mag in accelMagnitudes) {
      final dynamicResidual = (mag - meanGravity).abs();
      sumSquaredDynamic += dynamicResidual * dynamicResidual;
      if (dynamicResidual > peakDynamic) {
        peakDynamic = dynamicResidual;
      }
    }

    final rmsDynamic = math.sqrt(sumSquaredDynamic / n);

    // 2. Gyroscope Angular Velocity / Turn Rates (rad/s)
    double meanGyro = 0.0;
    double rmsGyro = 0.0;
    double peakGyro = 0.0;
    final m = gyroMagnitudes.length;

    if (m > 0) {
      final sumGyro = gyroMagnitudes.reduce((a, b) => a + b);
      meanGyro = sumGyro / m;

      double sumSquaredGyro = 0.0;
      for (final g in gyroMagnitudes) {
        sumSquaredGyro += g * g;
        if (g > peakGyro) {
          peakGyro = g;
        }
      }
      rmsGyro = math.sqrt(sumSquaredGyro / m);
    }

    // 3. Data Quality & Timing Method Classification
    // Require at least 20 samples over at least 3.5 seconds
    AgilityDataQuality quality;
    String timingMethod;
    String statusDesc;

    if (n < 20 || durationSeconds < 3.5) {
      quality = AgilityDataQuality.insufficientSamples;
      timingMethod = 'timer_assisted_5_10_5_shuttle';
      statusDesc =
          'Insufficient sensor samples ($n samples in ${durationSeconds.toStringAsFixed(1)}s). Recorded as Manual Shuttle.';
    } else if (m >= 20) {
      quality = AgilityDataQuality.verified;
      timingMethod = 'sensor_assisted_5_10_5_shuttle';
      statusDesc =
          'Sensor-Assisted Agility (Accelerometer & Gyroscope IMU verified, $n samples).';
    } else {
      quality = AgilityDataQuality.accelerometerOnly;
      timingMethod = 'sensor_assisted_5_10_5_shuttle';
      statusDesc =
          'Sensor-Assisted Agility (Accelerometer verified, $n samples. Gyroscope unavailable).';
    }

    return AgilitySensorSummary(
      sampleCount: n,
      durationSeconds: double.parse(durationSeconds.toStringAsFixed(2)),
      peakTurnVelocity: double.parse(peakGyro.toStringAsFixed(2)),
      rmsTurnVelocity: double.parse(rmsGyro.toStringAsFixed(2)),
      meanTurnVelocity: double.parse(meanGyro.toStringAsFixed(2)),
      peakDynamicAccel: double.parse(peakDynamic.toStringAsFixed(2)),
      rmsDynamicAccel: double.parse(rmsDynamic.toStringAsFixed(2)),
      dataQuality: quality,
      timingMethod: timingMethod,
      statusDescription: statusDesc,
    );
  }
}
