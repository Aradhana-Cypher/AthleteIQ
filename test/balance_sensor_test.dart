import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sensors_plus/sensors_plus.dart';
import 'package:athlete_iq/core/services/balance_sensor_service.dart';
import 'package:athlete_iq/models/assessment_result.dart';
import 'package:athlete_iq/features/assessment/assessment_result_screen.dart';

void main() {
  group('BalanceSensorService Math and Aggregation', () {
    test('Perfect stillness yields near-zero RMS acceleration variation', () {
      // 50 samples of constant 9.806 m/s^2 magnitude
      final accelMagnitudes = List.generate(50, (i) => 9.806);

      final summary = BalanceSensorService.computeSummary(
        accelMagnitudes: accelMagnitudes,
        gyroMagnitudes: [],
        durationSeconds: 5.0,
      );

      expect(summary.dataQuality, BalanceDataQuality.accelerometerOnly);
      expect(summary.hasUsableSensorData, isTrue);
      expect(summary.accelMeanMagnitude, closeTo(9.806, 0.01));
      expect(summary.accelRmsVariation, closeTo(0.0, 0.0001));
      expect(summary.accelMaxVariation, closeTo(0.0, 0.0001));
      expect(summary.gyroMeanVelocity, 0.0);
      expect(summary.gyroRmsVelocity, 0.0);
    });

    test('Baseline gravity accounts for arbitrary phone orientation', () {
      // Phone held at an angle where raw magnitude is sqrt(5.66^2 + 8.0^2) ~ 9.80 m/s^2
      final accelMagnitudes = List.generate(40, (i) => 9.80);

      final summary = BalanceSensorService.computeSummary(
        accelMagnitudes: accelMagnitudes,
        gyroMagnitudes: [],
        durationSeconds: 4.0,
      );

      expect(summary.accelMeanMagnitude, closeTo(9.80, 0.01));
      expect(summary.accelRmsVariation, closeTo(0.0, 0.0001));
    });

    test('Computes non-zero RMS acceleration variation under postural sway motion', () {
      // 30 samples oscillating around gravity baseline: 9.45 and 10.15 (sway of +/- 0.35)
      final accelMagnitudes = <double>[];
      for (int i = 0; i < 30; i++) {
        accelMagnitudes.add(i.isEven ? 10.15 : 9.45);
      }

      final summary = BalanceSensorService.computeSummary(
        accelMagnitudes: accelMagnitudes,
        gyroMagnitudes: [],
        durationSeconds: 3.5,
      );

      expect(summary.accelRmsVariation, greaterThan(0.001));
      expect(summary.accelMaxVariation, greaterThan(0.001));
    });

    test('Computes mean and RMS angular velocity correctly', () {
      // 30 samples with constant angular rotation magnitude 0.30 rad/s
      final gyroMagnitudes = List.generate(30, (i) => 0.30);
      final accelMagnitudes = List.generate(30, (i) => 9.80);

      final summary = BalanceSensorService.computeSummary(
        accelMagnitudes: accelMagnitudes,
        gyroMagnitudes: gyroMagnitudes,
        durationSeconds: 3.0,
      );

      expect(summary.dataQuality, BalanceDataQuality.verified);
      expect(summary.hasUsableSensorData, isTrue);
      expect(summary.gyroMeanVelocity, closeTo(0.30, 0.001));
      expect(summary.gyroRmsVelocity, closeTo(0.30, 0.001));
      expect(summary.gyroMaxVelocity, closeTo(0.30, 0.001));
    });

    test('Rejects short holds (<3s) or low sample counts (<20) as insufficientSamples', () {
      // 10 samples (less than 20)
      final fewSamples = List.generate(10, (i) => 9.80);

      final summaryFew = BalanceSensorService.computeSummary(
        accelMagnitudes: fewSamples,
        gyroMagnitudes: [],
        durationSeconds: 4.0,
      );
      expect(summaryFew.dataQuality, BalanceDataQuality.insufficientSamples);
      expect(summaryFew.hasUsableSensorData, isFalse);

      // Duration < 3.0s
      final shortDurationSamples = List.generate(25, (i) => 9.80);
      final summaryShort = BalanceSensorService.computeSummary(
        accelMagnitudes: shortDurationSamples,
        gyroMagnitudes: [],
        durationSeconds: 2.5,
      );
      expect(summaryShort.dataQuality, BalanceDataQuality.insufficientSamples);
      expect(summaryShort.hasUsableSensorData, isFalse);
    });

    test('Empty samples list classifies as unavailable', () {
      final summary = BalanceSensorService.computeSummary(
        accelMagnitudes: [],
        gyroMagnitudes: [],
        durationSeconds: 5.0,
      );

      expect(summary.dataQuality, BalanceDataQuality.unavailable);
      expect(summary.hasUsableSensorData, isFalse);
      expect(summary.sampleCount, 0);
    });
  });

  group('BalanceSensorService Live Lifecycle and Stream Ingestion', () {
    test('Collects from injected streams and cleans up on stop', () async {
      final accelController = StreamController<AccelerometerEvent>();
      final gyroController = StreamController<GyroscopeEvent>();

      final service = BalanceSensorService(
        customAccelStream: accelController.stream,
        customGyroStream: gyroController.stream,
      );

      service.startCollection();

      // Emit 25 accel events and 25 gyro events
      for (int i = 0; i < 25; i++) {
        accelController.add(AccelerometerEvent(0.0, 0.0, 9.8, DateTime.now()));
        gyroController.add(GyroscopeEvent(0.05, 0.05, 0.05, DateTime.now()));
      }

      await Future<void>.delayed(const Duration(milliseconds: 20));

      final summary = service.stopCollection();

      expect(summary.sampleCount, 25);
      expect(summary.hasUsableSensorData, isFalse); // Collection duration was < 3s in test
      expect(summary.dataQuality, BalanceDataQuality.insufficientSamples);
      expect(service.isCollecting, isFalse);

      service.dispose();
      await accelController.close();
      await gyroController.close();
    });

    test('Stream error handled gracefully without throwing', () async {
      final accelController = StreamController<AccelerometerEvent>();
      final gyroController = StreamController<GyroscopeEvent>();

      final service = BalanceSensorService(
        customAccelStream: accelController.stream,
        customGyroStream: gyroController.stream,
      );

      service.startCollection();

      // Add one normal event, then simulate sensor error
      accelController.add(AccelerometerEvent(0.0, 0.0, 9.8, DateTime.now()));
      accelController.addError(Exception('Hardware sensor bus disconnected'));

      await Future<void>.delayed(const Duration(milliseconds: 20));

      final summary = service.stopCollection();
      expect(summary.sampleCount, 1);
      expect(summary.dataQuality, BalanceDataQuality.insufficientSamples);
      expect(summary.hasUsableSensorData, isFalse);

      service.dispose();
      await accelController.close();
      await gyroController.close();
    });

    test('Cancel clears collection buffers immediately', () async {
      final accelController = StreamController<AccelerometerEvent>();
      final gyroController = StreamController<GyroscopeEvent>();
      final service = BalanceSensorService(
        customAccelStream: accelController.stream,
        customGyroStream: gyroController.stream,
      );

      service.startCollection();
      accelController.add(AccelerometerEvent(0.0, 0.0, 9.8, DateTime.now()));
      await Future<void>.delayed(const Duration(milliseconds: 10));

      service.cancel();
      expect(service.isCollecting, isFalse);

      // Subsequent stop returns empty summary
      final summary = service.stopCollection();
      expect(summary.sampleCount, 0);

      service.dispose();
      await accelController.close();
      await gyroController.close();
    });
  });

  group('AssessmentResult Model Sensor Serialization Compatibility', () {
    test('Serializes and deserializes full sensor fields', () {
      final result = AssessmentResult(
        id: 'bal_123',
        userId: 'user_456',
        type: 'Balance',
        rawMetric: 28.5,
        metricUnit: 'seconds',
        normalizedScore: 84,
        performanceRating: 'Advanced',
        strengthHighlight: 'Single-leg stance balance duration',
        focusArea: 'Ankle stabilizer control',
        timestamp: DateTime(2026, 10, 28, 10, 0),
        timingMethod: 'sensor_assisted_balance',
        protocolNotes:
            'Single-Leg Stance Balance Test (dominant leg • Sensor-Assisted)',
        accelRmsVariation: 0.34,
        gyroRmsVelocity: 0.12,
        sensorSampleCount: 142,
        sensorDataQuality: 'verified',
      );

      final map = result.toMap();
      expect(map['accelRmsVariation'], 0.34);
      expect(map['gyroRmsVelocity'], 0.12);
      expect(map['sensorSampleCount'], 142);
      expect(map['sensorDataQuality'], 'verified');

      final deserialized = AssessmentResult.fromMap(map, 'bal_123');
      expect(deserialized.accelRmsVariation, 0.34);
      expect(deserialized.gyroRmsVelocity, 0.12);
      expect(deserialized.sensorSampleCount, 142);
      expect(deserialized.sensorDataQuality, 'verified');
    });

    test('Backward compatibility: preserves legacy records without sensor fields', () {
      final legacyMap = <String, dynamic>{
        'userId': 'legacy_user',
        'type': 'Balance',
        'rawMetric': 22.0,
        'metricUnit': 'seconds',
        'normalizedScore': 75,
        'performanceRating': 'Good',
        'strengthHighlight': 'Balance',
        'focusArea': 'Form',
        'timestamp': DateTime(2026, 10, 28, 9, 0).toIso8601String(),
        'timingMethod': 'timer_assisted_manual_balance',
      };

      final deserialized = AssessmentResult.fromMap(legacyMap, 'legacy_doc');
      expect(deserialized.accelRmsVariation, isNull);
      expect(deserialized.gyroRmsVelocity, isNull);
      expect(deserialized.sensorSampleCount, isNull);
      expect(deserialized.sensorDataQuality, isNull);
    });
  });

  group('AssessmentResultScreen Balance UI Rendering', () {
    testWidgets('Renders sensor stability metrics when present', (tester) async {
      final result = AssessmentResult(
        id: 'test_bal_1',
        userId: 'u1',
        type: 'Balance',
        rawMetric: 32.0,
        metricUnit: 'seconds',
        normalizedScore: 88,
        performanceRating: 'Advanced',
        strengthHighlight: 'High ankle stability',
        focusArea: 'Close eyes on progression',
        timestamp: DateTime(2026, 10, 28, 10, 0),
        timingMethod: 'sensor_assisted_balance',
        protocolNotes:
            'Single-Leg Stance Balance Test (dominant leg • Sensor-Assisted)',
        accelRmsVariation: 0.28,
        gyroRmsVelocity: 0.15,
        sensorSampleCount: 160,
        sensorDataQuality: 'verified',
      );

      await tester.pumpWidget(
        MaterialApp(
          home: AssessmentResultScreen(result: result),
        ),
      );

      expect(find.text('POSTURAL STABILITY & SENSOR METRICS'), findsOneWidget);
      expect(find.text('0.28 m/s²'), findsOneWidget);
      expect(find.text('0.15 rad/s'), findsOneWidget);
      expect(find.text('160'), findsOneWidget);
      expect(
          find.textContaining('Verified (Accelerometer + Gyroscope)'), findsOneWidget);
      expect(
          find.textContaining('IMU measurements record device acceleration variation'),
          findsOneWidget);
    });

    testWidgets('Renders manual disclaimer when sensor metrics are null', (tester) async {
      final result = AssessmentResult(
        id: 'test_bal_2',
        userId: 'u1',
        type: 'Balance',
        rawMetric: 18.0,
        metricUnit: 'seconds',
        normalizedScore: 65,
        performanceRating: 'Average',
        strengthHighlight: 'Base balance',
        focusArea: 'Hip stability',
        timestamp: DateTime(2026, 10, 28, 10, 0),
        timingMethod: 'timer_assisted_manual_balance',
        protocolNotes: 'Single-Leg Stance Balance Test (dominant leg • Manual)',
        accelRmsVariation: null,
        gyroRmsVelocity: null,
        sensorSampleCount: null,
        sensorDataQuality: 'manualOnly',
      );

      await tester.pumpWidget(
        MaterialApp(
          home: AssessmentResultScreen(result: result),
        ),
      );

      expect(find.text('POSTURAL STABILITY & SENSOR METRICS'), findsOneWidget);
      expect(find.textContaining('Manual Stance Timing'), findsOneWidget);
      expect(
          find.textContaining('IMU measurements record device acceleration variation'),
          findsOneWidget);
    });
  });
}
