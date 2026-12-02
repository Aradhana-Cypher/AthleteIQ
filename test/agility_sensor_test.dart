import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sensors_plus/sensors_plus.dart';
import 'package:athlete_iq/core/services/agility_sensor_service.dart';
import 'package:athlete_iq/models/assessment_result.dart';
import 'package:athlete_iq/features/assessment/assessment_result_screen.dart';
import 'package:athlete_iq/features/assessment/live_assessment_screen.dart';

void main() {
  group('AgilitySensorService Math & Metric Computations', () {
    test('Constant acceleration yields zero dynamic acceleration variation', () {
      final accelMagnitudes = List.generate(40, (i) => 9.806);

      final summary = AgilitySensorService.computeSummary(
        accelMagnitudes: accelMagnitudes,
        gyroMagnitudes: [],
        durationSeconds: 4.5,
      );

      expect(summary.dataQuality, AgilityDataQuality.accelerometerOnly);
      expect(summary.hasUsableSensorData, isTrue);
      expect(summary.peakDynamicAccel, closeTo(0.0, 0.01));
      expect(summary.rmsDynamicAccel, closeTo(0.0, 0.01));
      expect(summary.peakTurnVelocity, 0.0);
      expect(summary.rmsTurnVelocity, 0.0);
    });

    test('Computes peak turn velocity and rotational dynamism correctly', () {
      // 30 samples: baseline 0.8 rad/s straight sprint, with 2 plant cuts reaching 4.5 rad/s
      final gyroMagnitudes = List.generate(
        30,
        (i) => (i == 10 || i == 20) ? 4.50 : 0.80,
      );
      final accelMagnitudes = List.generate(30, (i) => 9.80);

      final summary = AgilitySensorService.computeSummary(
        accelMagnitudes: accelMagnitudes,
        gyroMagnitudes: gyroMagnitudes,
        durationSeconds: 4.2,
      );

      expect(summary.dataQuality, AgilityDataQuality.verified);
      expect(summary.hasUsableSensorData, isTrue);
      expect(summary.timingMethod, 'sensor_assisted_5_10_5_shuttle');
      expect(summary.peakTurnVelocity, 4.50);
      expect(summary.rmsTurnVelocity, greaterThan(1.0));
      expect(summary.meanTurnVelocity, greaterThan(0.8));
    });

    test('Computes dynamic acceleration variation from gravity baseline during plant cuts', () {
      // 30 samples: gravity baseline ~9.8 m/s^2, plant cut spikes to 15.5 m/s^2
      final accelMagnitudes = List.generate(
        30,
        (i) => (i == 8 || i == 22) ? 15.5 : 9.8,
      );

      final summary = AgilitySensorService.computeSummary(
        accelMagnitudes: accelMagnitudes,
        gyroMagnitudes: [],
        durationSeconds: 4.0,
      );

      expect(summary.peakDynamicAccel, greaterThan(4.0));
      expect(summary.rmsDynamicAccel, greaterThan(1.0));
    });

    test('Rejects short trials (<3.5s) or low sample counts (<20) as insufficientSamples', () {
      // 10 samples (less than 20)
      final fewSamples = List.generate(10, (i) => 9.8);
      final summaryFew = AgilitySensorService.computeSummary(
        accelMagnitudes: fewSamples,
        gyroMagnitudes: [],
        durationSeconds: 4.5,
      );
      expect(summaryFew.dataQuality, AgilityDataQuality.insufficientSamples);
      expect(summaryFew.hasUsableSensorData, isFalse);
      expect(summaryFew.timingMethod, 'timer_assisted_5_10_5_shuttle');

      // Duration < 3.5s
      final shortDurationSamples = List.generate(25, (i) => 9.8);
      final summaryShort = AgilitySensorService.computeSummary(
        accelMagnitudes: shortDurationSamples,
        gyroMagnitudes: [],
        durationSeconds: 2.8,
      );
      expect(summaryShort.dataQuality, AgilityDataQuality.insufficientSamples);
      expect(summaryShort.hasUsableSensorData, isFalse);
    });

    test('Empty samples list classifies as unavailable', () {
      final summary = AgilitySensorService.computeSummary(
        accelMagnitudes: [],
        gyroMagnitudes: [],
        durationSeconds: 4.5,
      );

      expect(summary.dataQuality, AgilityDataQuality.unavailable);
      expect(summary.hasUsableSensorData, isFalse);
      expect(summary.sampleCount, 0);
    });
  });

  group('AgilitySensorService Live Lifecycle & Stream Ingestion', () {
    test('Collects from injected streams and cleans up on stop', () async {
      final accelController = StreamController<AccelerometerEvent>();
      final gyroController = StreamController<GyroscopeEvent>();

      final service = AgilitySensorService(
        customAccelStream: accelController.stream,
        customGyroStream: gyroController.stream,
      );

      service.startCollection();
      expect(service.isCollecting, isTrue);

      // Emit 25 accel events and 25 gyro events
      for (int i = 0; i < 25; i++) {
        accelController.add(AccelerometerEvent(1.0, 0.5, 9.8, DateTime.now()));
        gyroController.add(GyroscopeEvent(0.2, 0.5, 1.2, DateTime.now()));
      }

      await Future<void>.delayed(const Duration(milliseconds: 20));

      final summary = service.stopCollection(durationSeconds: 4.2);

      expect(summary.sampleCount, 25);
      expect(summary.dataQuality, AgilityDataQuality.verified);
      expect(summary.hasUsableSensorData, isTrue);
      expect(service.isCollecting, isFalse);

      service.dispose();
      await accelController.close();
      await gyroController.close();
    });

    test('Stream error handled gracefully without throwing', () async {
      final accelController = StreamController<AccelerometerEvent>();
      final gyroController = StreamController<GyroscopeEvent>();

      final service = AgilitySensorService(
        customAccelStream: accelController.stream,
        customGyroStream: gyroController.stream,
      );

      service.startCollection();

      accelController.add(AccelerometerEvent(0.0, 0.0, 9.8, DateTime.now()));
      accelController.addError(Exception('Hardware sensor disconnected'));

      await Future<void>.delayed(const Duration(milliseconds: 20));

      final summary = service.stopCollection(durationSeconds: 2.0);
      expect(summary.sampleCount, 1);
      expect(summary.dataQuality, AgilityDataQuality.insufficientSamples);
      expect(summary.hasUsableSensorData, isFalse);

      service.dispose();
      await accelController.close();
      await gyroController.close();
    });

    test('Cancel clears collection buffers immediately', () async {
      final accelController = StreamController<AccelerometerEvent>();
      final gyroController = StreamController<GyroscopeEvent>();

      final service = AgilitySensorService(
        customAccelStream: accelController.stream,
        customGyroStream: gyroController.stream,
      );

      service.startCollection();
      accelController.add(AccelerometerEvent(0.0, 0.0, 9.8, DateTime.now()));
      await Future<void>.delayed(const Duration(milliseconds: 10));

      service.cancel();
      expect(service.isCollecting, isFalse);

      final summary = service.stopCollection(durationSeconds: 4.0);
      expect(summary.sampleCount, 0);

      service.dispose();
      await accelController.close();
      await gyroController.close();
    });
  });

  group('AssessmentResult Model Agility Serialization Compatibility', () {
    test('Serializes and deserializes full agility sensor fields and checkpoint splits', () {
      final result = AssessmentResult(
        id: 'ag_123',
        userId: 'u_ag',
        type: 'Agility',
        rawMetric: 4.45,
        metricUnit: 'seconds',
        normalizedScore: 91,
        performanceRating: 'Excellent',
        strengthHighlight: 'Explosive lateral cuts',
        focusArea: 'Low center of gravity',
        timestamp: DateTime(2026, 10, 28, 11, 30),
        timingMethod: 'sensor_assisted_5_10_5_shuttle',
        protocolNotes: '5-10-5 Pro Agility Shuttle Protocol (Sensor-Assisted)',
        sensorSampleCount: 120,
        sensorDataQuality: 'verified',
        agilityPeakTurnVelocity: 4.85,
        agilityRmsTurnVelocity: 2.10,
        agilityPeakDynamicAccel: 5.60,
        agilityRmsDynamicAccel: 2.25,
        checkpointSplits: [1.30, 2.05, 1.10],
      );

      final map = result.toMap();
      expect(map['agilityPeakTurnVelocity'], 4.85);
      expect(map['agilityRmsTurnVelocity'], 2.10);
      expect(map['agilityPeakDynamicAccel'], 5.60);
      expect(map['agilityRmsDynamicAccel'], 2.25);
      expect(map['checkpointSplits'], [1.30, 2.05, 1.10]);
      expect(map['sensorSampleCount'], 120);
      expect(map['sensorDataQuality'], 'verified');

      final deserialized = AssessmentResult.fromMap(map, 'ag_123');
      expect(deserialized.agilityPeakTurnVelocity, 4.85);
      expect(deserialized.agilityRmsTurnVelocity, 2.10);
      expect(deserialized.agilityPeakDynamicAccel, 5.60);
      expect(deserialized.agilityRmsDynamicAccel, 2.25);
      expect(deserialized.checkpointSplits, [1.30, 2.05, 1.10]);
    });

    test('Backward compatibility: preserves legacy records without agility sensor fields', () {
      final legacyMap = <String, dynamic>{
        'userId': 'legacy_user',
        'type': 'Agility',
        'rawMetric': 4.80,
        'metricUnit': 'seconds',
        'normalizedScore': 84,
        'performanceRating': 'Good',
        'strengthHighlight': 'Agility',
        'focusArea': 'Foot plant',
        'timestamp': DateTime(2026, 10, 28, 10, 0).toIso8601String(),
        'timingMethod': 'timer_assisted_5_10_5_shuttle',
      };

      final deserialized = AssessmentResult.fromMap(legacyMap, 'legacy_ag_doc');
      expect(deserialized.agilityPeakTurnVelocity, isNull);
      expect(deserialized.agilityRmsTurnVelocity, isNull);
      expect(deserialized.agilityPeakDynamicAccel, isNull);
      expect(deserialized.agilityRmsDynamicAccel, isNull);
      expect(deserialized.checkpointSplits, isNull);
    });
  });

  group('AssessmentResultScreen Agility UI Rendering', () {
    testWidgets('Renders change-of-direction metrics and checkpoint splits when present', (tester) async {
      final result = AssessmentResult(
        id: 'test_ag_1',
        userId: 'u1',
        type: 'Agility',
        rawMetric: 4.50,
        metricUnit: 'seconds',
        normalizedScore: 90,
        performanceRating: 'Excellent',
        strengthHighlight: 'Quick 180 cuts',
        focusArea: 'Stay low',
        timestamp: DateTime(2026, 10, 28, 11, 30),
        timingMethod: 'sensor_assisted_5_10_5_shuttle',
        protocolNotes: '5-10-5 Pro Agility Shuttle Protocol (Sensor-Assisted)',
        sensorSampleCount: 135,
        sensorDataQuality: 'verified',
        agilityPeakTurnVelocity: 4.70,
        agilityRmsTurnVelocity: 2.05,
        agilityPeakDynamicAccel: 5.40,
        agilityRmsDynamicAccel: 2.15,
        checkpointSplits: [1.35, 2.05, 1.10],
      );

      await tester.pumpWidget(
        MaterialApp(
          home: AssessmentResultScreen(result: result),
        ),
      );

      expect(find.text('CHANGE-OF-DIRECTION & MOVEMENT METRICS'), findsOneWidget);
      expect(find.text('4.7 rad/s'), findsOneWidget);
      expect(find.text('5.4 m/s²'), findsOneWidget);
      expect(find.text('135'), findsOneWidget);
      expect(find.text('SPLIT 1 (5 YD)'), findsOneWidget);
      expect(find.text('1.35 s'), findsOneWidget);
      expect(find.text('SPLIT 2 (10 YD)'), findsOneWidget);
      expect(find.text('2.05 s'), findsOneWidget);
      expect(find.text('SPLIT 3 (5 YD)'), findsOneWidget);
      expect(find.text('1.1 s'), findsOneWidget);
      expect(find.textContaining('Verified (Accelerometer + Gyroscope)'), findsOneWidget);
      expect(find.textContaining('IMU measurements record rotational velocity and dynamic acceleration'), findsOneWidget);
    });

    testWidgets('Renders manual fallback notice when agility sensor data is absent', (tester) async {
      final result = AssessmentResult(
        id: 'test_ag_2',
        userId: 'u1',
        type: 'Agility',
        rawMetric: 5.10,
        metricUnit: 'seconds',
        normalizedScore: 78,
        performanceRating: 'Good',
        strengthHighlight: 'Solid shuttle completion',
        focusArea: 'Cone plant',
        timestamp: DateTime(2026, 10, 28, 11, 30),
        timingMethod: 'timer_assisted_5_10_5_shuttle',
        protocolNotes: '5-10-5 Pro Agility Shuttle Protocol (Manual Checkpoints)',
        sensorSampleCount: null,
        sensorDataQuality: 'manualOnly',
        agilityPeakTurnVelocity: null,
        agilityRmsTurnVelocity: null,
        agilityPeakDynamicAccel: null,
        agilityRmsDynamicAccel: null,
        checkpointSplits: [1.60, 2.20, 1.30],
      );

      await tester.pumpWidget(
        MaterialApp(
          home: AssessmentResultScreen(result: result),
        ),
      );

      expect(find.text('CHANGE-OF-DIRECTION & MOVEMENT METRICS'), findsOneWidget);
      expect(find.textContaining('Manual Shuttle Timing'), findsOneWidget);
      expect(find.text('SPLIT 1 (5 YD)'), findsOneWidget);
      expect(find.text('1.6 s'), findsOneWidget);
      expect(find.textContaining('IMU measurements record rotational velocity and dynamic acceleration'), findsOneWidget);
    });

    testWidgets('Renders without RenderFlex overflow on narrow 360dp mobile viewport', (tester) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final result = AssessmentResult(
        id: 'test_ag_overflow',
        userId: 'u1',
        type: 'Agility',
        rawMetric: 4.50,
        metricUnit: 'seconds',
        normalizedScore: 90,
        performanceRating: 'Excellent',
        strengthHighlight: 'Quick 180 cuts',
        focusArea: 'Stay low',
        timestamp: DateTime(2026, 10, 28, 11, 30),
        timingMethod: 'sensor_assisted_5_10_5_shuttle',
        protocolNotes: '5-10-5 Pro Agility Shuttle Protocol (Sensor-Assisted)',
        sensorSampleCount: 135,
        sensorDataQuality: 'verified',
        agilityPeakTurnVelocity: 4.70,
        agilityRmsTurnVelocity: 2.05,
        agilityPeakDynamicAccel: 5.40,
        agilityRmsDynamicAccel: 2.15,
        checkpointSplits: [1.35, 2.05, 1.10],
      );

      await tester.pumpWidget(
        MaterialApp(
          home: AssessmentResultScreen(result: result),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('CHANGE-OF-DIRECTION & MOVEMENT METRICS'), findsOneWidget);
    });

    testWidgets('LiveAssessmentScreen renders agility cone diagram and IMU tracking sub-label without RenderFlex overflow on narrow 360dp viewport', (tester) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final testData = {
        'type': 'Agility',
        'title': '🔄 5-10-5 Shuttle Protocol',
        'icon': Icons.loop_rounded,
        'color': Colors.blue,
        'metricUnit': 'seconds',
        'duration': '2 - 4 mins',
      };

      await tester.pumpWidget(
        MaterialApp(
          home: LiveAssessmentScreen(testData: testData),
        ),
      );

      // Advance through 3-second countdown into live assessment view
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();

      // Assert zero exceptions / no RenderFlex overflow
      expect(tester.takeException(), isNull);

      // Verify agility cone diagram and IMU tracking sub-label are visible
      expect(find.text('Cone 2 (Left)'), findsOneWidget);
      expect(find.text('Cone 1 (Center)'), findsOneWidget);
      expect(find.text('Cone 3 (Right)'), findsOneWidget);
      expect(find.text('IMU turn & deceleration tracking • Tap cone on touch'), findsOneWidget);

      // Cleanly unmount to cancel live ticker timer
      await tester.pumpWidget(const SizedBox());
    });
  });
}
