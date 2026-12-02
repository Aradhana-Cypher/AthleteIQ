import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:sensors_plus/sensors_plus.dart';

/// Data quality classification for sensor-assisted balance assessment
enum BalanceDataQuality {
  /// Both accelerometer and gyroscope collected sufficient samples (>= 20 samples over >= 3.0s)
  verified,

  /// Accelerometer data was collected, but gyroscope stream was unavailable or empty
  accelerometerOnly,

  /// Test was active, but fewer than 20 samples were collected (sampling rate too low or interrupted)
  insufficientSamples,

  /// Sensor streams were completely unavailable (e.g. desktop/web or platform error)
  unavailable,

  /// Manual test was conducted without sensors
  manualOnly,
}

/// Structured summary statistics for smartphone IMU sensor balance assessment
class BalanceSensorSummary {
  /// Total accelerometer samples recorded during the test interval
  final int sampleCount;

  /// Duration of active sensor collection in seconds
  final double durationSeconds;

  /// Mean acceleration magnitude (including gravity baseline vector, in m/s^2)
  /// Formula: \bar{a}_{mag} = \frac{1}{N} \sum_{i=1}^N \sqrt{a_{x,i}^2 + a_{y,i}^2 + a_{z,i}^2}
  final double accelMeanMagnitude;

  /// Root-mean-square acceleration variation from the baseline gravity mean (in m/s^2)
  /// Represents postural tremor and involuntary sway intensity.
  /// Formula: \text{RMS}_{\Delta a} = \sqrt{\frac{1}{N} \sum_{i=1}^N (a_{mag,i} - \bar{a}_{mag})^2}
  final double accelRmsVariation;

  /// Maximum absolute deviation from the baseline gravity mean (in m/s^2)
  /// Formula: \max_i |a_{mag,i} - \bar{a}_{mag}|
  final double accelMaxVariation;

  /// Mean angular velocity magnitude (in rad/s)
  /// Formula: \bar{\omega} = \frac{1}{M} \sum_{i=1}^M \sqrt{\omega_{x,i}^2 + \omega_{y,i}^2 + \omega_{z,i}^2}
  final double gyroMeanVelocity;

  /// Root-mean-square angular velocity (in rad/s)
  /// Represents rotational instability and torso sway rate.
  /// Formula: \text{RMS}_\omega = \sqrt{\frac{1}{M} \sum_{i=1}^M \omega_{mag,i}^2}
  final double gyroRmsVelocity;

  /// Maximum peak angular velocity recorded (in rad/s)
  final double gyroMaxVelocity;

  /// Evaluated data-quality classification
  final BalanceDataQuality dataQuality;

  /// Standardized timing method identifier
  final String timingMethod;

  /// Transparent human-readable protocol label
  final String statusDescription;

  const BalanceSensorSummary({
    required this.sampleCount,
    required this.durationSeconds,
    required this.accelMeanMagnitude,
    required this.accelRmsVariation,
    required this.accelMaxVariation,
    required this.gyroMeanVelocity,
    required this.gyroRmsVelocity,
    required this.gyroMaxVelocity,
    required this.dataQuality,
    required this.timingMethod,
    required this.statusDescription,
  });

  /// Factory for empty, unavailable, or failed sensor collection
  factory BalanceSensorSummary.unavailable({
    BalanceDataQuality quality = BalanceDataQuality.unavailable,
    String reason = 'Sensors unavailable on this platform or device',
    double duration = 0.0,
  }) {
    return BalanceSensorSummary(
      sampleCount: 0,
      durationSeconds: duration,
      accelMeanMagnitude: 0.0,
      accelRmsVariation: 0.0,
      accelMaxVariation: 0.0,
      gyroMeanVelocity: 0.0,
      gyroRmsVelocity: 0.0,
      gyroMaxVelocity: 0.0,
      dataQuality: quality,
      timingMethod: 'timer_assisted_manual_balance',
      statusDescription: reason,
    );
  }

  /// Whether sufficient sensor data was collected to substantiate a sensor-assisted label
  bool get hasUsableSensorData =>
      dataQuality == BalanceDataQuality.verified ||
      dataQuality == BalanceDataQuality.accelerometerOnly;

  Map<String, dynamic> toMap() {
    return {
      'sampleCount': sampleCount,
      'durationSeconds': durationSeconds,
      'accelMeanMagnitude': accelMeanMagnitude,
      'accelRmsVariation': accelRmsVariation,
      'accelMaxVariation': accelMaxVariation,
      'gyroMeanVelocity': gyroMeanVelocity,
      'gyroRmsVelocity': gyroRmsVelocity,
      'gyroMaxVelocity': gyroMaxVelocity,
      'dataQuality': dataQuality.name,
      'timingMethod': timingMethod,
      'statusDescription': statusDescription,
    };
  }
}

/// Service managing device accelerometer and gyroscope subscriptions for the
/// Single-Leg Stance Balance assessment.
///
/// Ensures clean lifecycle management, stream cancellation, error tolerance,
/// and support for injected test streams.
class BalanceSensorService {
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

  BalanceSensorService({
    Stream<AccelerometerEvent>? customAccelStream,
    Stream<GyroscopeEvent>? customGyroStream,
  })  : _injectedAccelStream = customAccelStream,
        _injectedGyroStream = customGyroStream;

  bool get isCollecting => _isCollecting;
  int get sampleCount => _accelMagnitudes.length;
  bool get hasEncounteredError => _hasEncounteredError;

  /// Starts listening to device sensors. Resets all buffers from any previous attempts.
  void startCollection() {
    // Cancel any active subscriptions and clear attempt data
    cancel();

    _collectionStartTime = DateTime.now();
    _collectionStopTime = null;
    _isCollecting = true;
    _hasEncounteredError = false;
    _lastErrorMessage = null;
    _accelMagnitudes.clear();
    _gyroMagnitudes.clear();

    // 1. Subscribe to accelerometer & gyroscope within a guarded zone
    // to catch any asynchronous MissingPluginExceptions on desktop, web, or test runs.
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
            debugPrint('[BalanceSensorService] Accelerometer stream error: $err');
            _hasEncounteredError = true;
            _lastErrorMessage = err.toString();
          },
          cancelOnError: false,
        );
      } catch (e) {
        debugPrint('[BalanceSensorService] Accelerometer subscription failed: $e');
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
            debugPrint('[BalanceSensorService] Gyroscope stream error: $err');
          },
          cancelOnError: false,
        );
      } catch (e) {
        debugPrint('[BalanceSensorService] Gyroscope subscription failed: $e');
      }
    }, (error, stack) {
      debugPrint('[BalanceSensorService] Async platform sensor initialization error: $error');
      _hasEncounteredError = true;
      _lastErrorMessage = error.toString();
    });
  }

  /// Stops collection, cancels sensor subscriptions, and computes defensible summary statistics.
  BalanceSensorSummary stopCollection() {
    _collectionStopTime = DateTime.now();
    _isCollecting = false;

    _accelSubscription?.cancel();
    _accelSubscription = null;
    _gyroSubscription?.cancel();
    _gyroSubscription = null;

    final durationSeconds = _collectionStartTime != null &&
            _collectionStopTime != null
        ? _collectionStopTime!.difference(_collectionStartTime!).inMilliseconds /
            1000.0
        : 0.0;

    return computeSummary(
      accelMagnitudes: List.unmodifiable(_accelMagnitudes),
      gyroMagnitudes: List.unmodifiable(_gyroMagnitudes),
      durationSeconds: durationSeconds,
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

  /// Pure mathematical computation of balance summary metrics.
  /// Decoupled from hardware so it can be thoroughly tested with synthetic/mock data.
  static BalanceSensorSummary computeSummary({
    required List<double> accelMagnitudes,
    required List<double> gyroMagnitudes,
    required double durationSeconds,
    bool hasError = false,
    String? errorMessage,
  }) {
    if (accelMagnitudes.isEmpty) {
      return BalanceSensorSummary.unavailable(
        quality: BalanceDataQuality.unavailable,
        reason: hasError
            ? 'Sensor stream failed: ${errorMessage ?? "Unknown error"}'
            : 'No sensor samples were captured during the test window',
        duration: durationSeconds,
      );
    }

    final n = accelMagnitudes.length;

    // 1. Accelerometer Baseline Gravity Vector Adjustment
    // Calculate mean baseline magnitude (dominantly 1g ~9.81 m/s^2 plus mean tilt)
    final sumAccel = accelMagnitudes.reduce((a, b) => a + b);
    final meanAccel = sumAccel / n;

    // Calculate residuals: Delta a_i = a_{mag,i} - meanAccel
    double sumSquaredResiduals = 0.0;
    double maxDeviation = 0.0;

    for (final mag in accelMagnitudes) {
      final deviation = (mag - meanAccel).abs();
      sumSquaredResiduals += deviation * deviation;
      if (deviation > maxDeviation) {
        maxDeviation = deviation;
      }
    }

    final rmsAccelVariation = math.sqrt(sumSquaredResiduals / n);

    // 2. Gyroscope Rotational Motion Calculation (rad/s)
    double meanGyro = 0.0;
    double rmsGyro = 0.0;
    double maxGyro = 0.0;
    final m = gyroMagnitudes.length;

    if (m > 0) {
      final sumGyro = gyroMagnitudes.reduce((a, b) => a + b);
      meanGyro = sumGyro / m;

      double sumSquaredGyro = 0.0;
      for (final g in gyroMagnitudes) {
        sumSquaredGyro += g * g;
        if (g > maxGyro) {
          maxGyro = g;
        }
      }
      rmsGyro = math.sqrt(sumSquaredGyro / m);
    }

    // 3. Data Quality & Timing Method Classification
    // Require at least 20 samples over at least 3.0 seconds to qualify as sensor-assisted
    BalanceDataQuality quality;
    String timingMethod;
    String statusDesc;

    if (n < 20 || durationSeconds < 3.0) {
      quality = BalanceDataQuality.insufficientSamples;
      timingMethod = 'timer_assisted_manual_balance';
      statusDesc =
          'Insufficient sensor samples ($n samples in ${durationSeconds.toStringAsFixed(1)}s). Recorded as Manual Balance.';
    } else if (m >= 20) {
      quality = BalanceDataQuality.verified;
      timingMethod = 'sensor_assisted_balance';
      statusDesc =
          'Sensor-Assisted Balance (Accelerometer & Gyroscope IMU verified, $n samples).';
    } else {
      quality = BalanceDataQuality.accelerometerOnly;
      timingMethod = 'sensor_assisted_balance';
      statusDesc =
          'Sensor-Assisted Balance (Accelerometer verified, $n samples. Gyroscope unavailable).';
    }

    return BalanceSensorSummary(
      sampleCount: n,
      durationSeconds: double.parse(durationSeconds.toStringAsFixed(2)),
      accelMeanMagnitude: double.parse(meanAccel.toStringAsFixed(3)),
      accelRmsVariation: double.parse(rmsAccelVariation.toStringAsFixed(3)),
      accelMaxVariation: double.parse(maxDeviation.toStringAsFixed(3)),
      gyroMeanVelocity: double.parse(meanGyro.toStringAsFixed(3)),
      gyroRmsVelocity: double.parse(rmsGyro.toStringAsFixed(3)),
      gyroMaxVelocity: double.parse(maxGyro.toStringAsFixed(3)),
      dataQuality: quality,
      timingMethod: timingMethod,
      statusDescription: statusDesc,
    );
  }
}
