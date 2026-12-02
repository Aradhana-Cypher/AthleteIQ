import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:athlete_iq/core/services/endurance_service.dart';
import 'package:athlete_iq/core/utils/scoring_engine.dart';
import 'package:athlete_iq/models/assessment_result.dart';
import 'package:athlete_iq/features/assessment/assessment_result_screen.dart';
import 'package:athlete_iq/features/assessment/assessment_instructions_screen.dart';

void main() {
  group('ScoringEngine Cooper VO2 Max & Pace Calculations', () {
    test('Cooper VO2 Max formula calculates expected athletic values', () {
      // 2400m over 12 mins -> (2400 - 504.9) / 44.73 = 1895.1 / 44.73 = 42.3675... -> 42.4
      expect(ScoringEngine.calculateCooperVo2Max(2400.0), 42.4);

      // 3000m over 12 mins -> (3000 - 504.9) / 44.73 = 2495.1 / 44.73 = 55.779... -> 55.8
      expect(ScoringEngine.calculateCooperVo2Max(3000.0), 55.8);

      // 1600m over 12 mins -> (1600 - 504.9) / 44.73 = 1095.1 / 44.73 = 24.482... -> 24.5
      expect(ScoringEngine.calculateCooperVo2Max(1600.0), 24.5);

      // Distance under 504.9m clamps to 0.0 without negative values
      expect(ScoringEngine.calculateCooperVo2Max(450.0), 0.0);
      expect(ScoringEngine.calculateCooperVo2Max(0.0), 0.0);
    });

    test('Pace calculation and string formatting', () {
      // 2400m in 720s (12 mins) -> 12 / 2.4 = 5.00 min/km -> "5:00 /km"
      final pace1 = ScoringEngine.calculatePaceMinKm(2400.0, 720.0);
      expect(pace1, 5.0);
      expect(ScoringEngine.formatPace(pace1), '5:00 /km');

      // 3000m in 720s (12 mins) -> 12 / 3.0 = 4.00 min/km -> "4:00 /km"
      final pace2 = ScoringEngine.calculatePaceMinKm(3000.0, 720.0);
      expect(pace2, 4.0);
      expect(ScoringEngine.formatPace(pace2), '4:00 /km');

      // Zero or invalid values handle gracefully without throwing
      expect(ScoringEngine.calculatePaceMinKm(0.0, 720.0), 0.0);
      expect(ScoringEngine.formatPace(0.0), '--:-- /km');
    });

    test('Provisional Sanity Bounds: Cooper 12-Min vs Plank Hold', () {
      // Cooper Protocol bounds:
      // Incomplete trial (<400m)
      final tooShort = ScoringEngine.validateRawMetric(
        'Endurance',
        350.0,
        protocol: 'cooper',
      );
      expect(tooShort.isValid, isFalse);
      expect(tooShort.errorMessage, contains('insufficient for a scored Cooper endurance test'));

      // Implausible world record pace (>5000m)
      final tooFast = ScoringEngine.validateRawMetric(
        'Endurance',
        5200.0,
        protocol: 'cooper',
      );
      expect(tooFast.isValid, isFalse);
      expect(tooFast.errorMessage, contains('faster than world record 12-minute pace'));

      // Valid Cooper distance
      expect(
        ScoringEngine.validateRawMetric('Endurance', 2400.0, protocol: 'cooper').isValid,
        isTrue,
      );

      // Plank Hold Protocol bounds (default when protocol is null or 'plank')
      final incompletePlank = ScoringEngine.validateRawMetric('Endurance', 10.0);
      expect(incompletePlank.isValid, isFalse);
      expect(incompletePlank.errorMessage, contains('Plank hold was under 15 seconds'));

      final validPlank = ScoringEngine.validateRawMetric('Endurance', 120.0);
      expect(validPlank.isValid, isTrue);
    });

    test('Score normalization: Cooper distance vs Plank Hold duration', () {
      // Cooper Protocol: 1500m -> 30, 3200m -> 100
      expect(
        ScoringEngine.normalizeScore('Endurance', 1500.0, protocol: 'cooper'),
        30.0,
      );
      expect(
        ScoringEngine.normalizeScore('Endurance', 3200.0, protocol: 'cooper'),
        100.0,
      );
      expect(
        ScoringEngine.normalizeScore('Endurance', 2350.0, protocol: 'cooper'),
        65.0,
      );

      // Default Plank Protocol: 30s -> 30, 360s -> 100
      expect(ScoringEngine.normalizeScore('Endurance', 30.0), 30.0);
      expect(ScoringEngine.normalizeScore('Endurance', 360.0), 100.0);
    });
  });

  group('EnduranceService Lifecycle, Mock GPS Ingestion & Lap Counting', () {
    test('Haversine distance calculation is accurate', () {
      final distance = EnduranceService.calculateHaversineDistance(
        12.971600,
        77.594600,
        12.971600,
        77.594600,
      );
      expect(distance, closeTo(0.0, 0.001));

      // ~30m northward displacement
      final distance30m = EnduranceService.calculateHaversineDistance(
        12.971600,
        77.594600,
        12.971870,
        77.594600,
      );
      expect(distance30m, closeTo(30.0, 0.5));
    });

    test('Manual track lap counter records and aggregates distance', () {
      final service = EnduranceService();
      service.startCooper();

      expect(service.lapCount, 0);
      expect(service.currentDistanceMeters, 0.0);

      service.recordLap(); // 1 lap -> 400m
      expect(service.lapCount, 1);
      expect(service.currentDistanceMeters, 400.0);

      service.recordLap(); // 2 laps -> 800m
      expect(service.lapCount, 2);
      expect(service.currentDistanceMeters, 800.0);

      final summary = service.stopCollection(durationSeconds: 720.0);
      expect(summary.lapCount, 2);
      expect(summary.distanceMeters, 800.0);
      expect(summary.dataQuality, EnduranceDataQuality.manualTrackLaps);
      expect(summary.timingMethod, 'manual_track_cooper_12min');
      service.dispose();
    });

    test('Injected GPS stream aggregates cumulative distance and filters noise', () async {
      final service = EnduranceService();
      final controller = StreamController<Position>.broadcast();

      await service.startCooper(customPositionStream: controller.stream);

      final now = DateTime.now();

      // Emit 15 GPS fixes along a 700m course (~50m per interval)
      for (int i = 0; i < 15; i++) {
        controller.add(
          Position(
            longitude: 77.594600,
            latitude: 12.971600 + (i * 0.000450), // ~50m per fix
            timestamp: now.add(Duration(seconds: i * 48)),
            accuracy: 5.0,
            altitude: 900.0,
            altitudeAccuracy: 1.0,
            heading: 0.0,
            headingAccuracy: 1.0,
            speed: 3.0,
            speedAccuracy: 0.2,
          ),
        );
      }

      await pumpEventQueue();

      expect(service.sampleCount, 15);
      expect(service.currentDistanceMeters, greaterThan(600.0));

      final summary = service.stopCollection(durationSeconds: 720.0);
      expect(summary.dataQuality, EnduranceDataQuality.gpsVerified);
      expect(summary.timingMethod, 'gps_assisted_cooper_12min');
      expect(summary.estimatedVo2Max, greaterThan(0.0));
      expect(summary.averagePaceMinKm, greaterThan(0.0));

      await controller.close();
      service.dispose();
    });

    test('Canceling clears buffers and resets state cleanly', () {
      final service = EnduranceService();
      service.startCooper();
      service.recordLap();
      service.recordLap();
      expect(service.lapCount, 2);

      service.cancel();
      expect(service.lapCount, 0);
      expect(service.currentDistanceMeters, 0.0);
      expect(service.isCollecting, isFalse);
      service.dispose();
    });
  });

  group('AssessmentResult Model Endurance Serialization Compatibility', () {
    test('Serializes and deserializes Cooper protocol fields', () {
      final result = AssessmentResult(
        id: 'cooper-12min-1',
        userId: 'athlete-100',
        type: 'Endurance',
        rawMetric: 2400.0,
        metricUnit: 'm',
        normalizedScore: 67.0,
        performanceRating: 'Good',
        strengthHighlight: 'High aerobic pacing',
        focusArea: 'Speed reserve',
        timestamp: DateTime(2026, 10, 28, 10, 0),
        timingMethod: 'gps_assisted_cooper_12min',
        protocolNotes: '12-Minute Cooper Aerobic Run/Walk Protocol',
        enduranceProtocol: 'cooper',
        enduranceDistanceMeters: 2400.0,
        enduranceLapCount: 6,
        enduranceEstimatedVo2Max: 42.4,
        endurancePaceMinKm: 5.0,
        enduranceDurationSeconds: 720.0,
        sensorDataQuality: 'gpsVerified',
        sensorSampleCount: 15,
      );

      final map = result.toMap();
      expect(map['enduranceProtocol'], 'cooper');
      expect(map['enduranceDistanceMeters'], 2400.0);
      expect(map['enduranceLapCount'], 6);
      expect(map['enduranceEstimatedVo2Max'], 42.4);
      expect(map['endurancePaceMinKm'], 5.0);
      expect(map['enduranceDurationSeconds'], 720.0);

      final reconstructed = AssessmentResult.fromMap(map, 'cooper-12min-1');
      expect(reconstructed.enduranceProtocol, 'cooper');
      expect(reconstructed.enduranceDistanceMeters, 2400.0);
      expect(reconstructed.enduranceLapCount, 6);
      expect(reconstructed.enduranceEstimatedVo2Max, 42.4);
      expect(reconstructed.endurancePaceMinKm, 5.0);
      expect(reconstructed.enduranceDurationSeconds, 720.0);
    });

    test('Legacy record without enduranceDurationSeconds deserializes with null default', () {
      final legacyMap = <String, dynamic>{
        'userId': 'athlete-99',
        'type': 'Endurance',
        'rawMetric': 180.0,
        'metricUnit': 's',
        'normalizedScore': 60.0,
        'performanceRating': 'Good',
        'strengthHighlight': 'Core stability',
        'focusArea': 'Breathing control',
      };

      final result = AssessmentResult.fromMap(legacyMap, 'legacy-plank');
      expect(result.type, 'Endurance');
      expect(result.rawMetric, 180.0);
      expect(result.enduranceProtocol, isNull);
      expect(result.enduranceDistanceMeters, isNull);
      expect(result.enduranceLapCount, isNull);
      expect(result.enduranceEstimatedVo2Max, isNull);
      expect(result.enduranceDurationSeconds, isNull);
    });

    test('Explicit null enduranceDurationSeconds in map deserializes as null', () {
      final mapWithExplicitNull = <String, dynamic>{
        'userId': 'athlete-99',
        'type': 'Endurance',
        'rawMetric': 2400.0,
        'metricUnit': 'm',
        'normalizedScore': 65.0,
        'performanceRating': 'Good',
        'strengthHighlight': 'Aerobic endurance',
        'focusArea': 'Pacing',
        'enduranceProtocol': 'cooper',
        'enduranceDurationSeconds': null,
      };

      final result = AssessmentResult.fromMap(mapWithExplicitNull, 'cooper-null-duration');
      expect(result.enduranceDurationSeconds, isNull);
    });

    test('Numeric integer enduranceDurationSeconds in map safely parses to double', () {
      final mapWithInt = <String, dynamic>{
        'userId': 'athlete-99',
        'type': 'Endurance',
        'rawMetric': 2400.0,
        'metricUnit': 'm',
        'normalizedScore': 65.0,
        'performanceRating': 'Good',
        'strengthHighlight': 'Aerobic endurance',
        'focusArea': 'Pacing',
        'enduranceProtocol': 'cooper',
        'enduranceDurationSeconds': 720, // Integer in JSON
      };

      final result = AssessmentResult.fromMap(mapWithInt, 'cooper-int-duration');
      expect(result.enduranceDurationSeconds, 720.0);
      expect(result.enduranceDurationSeconds, isA<double>());
    });

    test('Plank and non-Endurance constructor calls retain null duration', () {
      // Plank attempt
      final plank = AssessmentResult(
        id: 'plank-1',
        userId: 'athlete-1',
        type: 'Endurance',
        rawMetric: 65.0,
        metricUnit: 's',
        normalizedScore: 50.0,
        performanceRating: 'Average',
        strengthHighlight: 'Core',
        focusArea: 'Form',
        timestamp: DateTime.now(),
        enduranceProtocol: 'plank',
      );
      expect(plank.enduranceDurationSeconds, isNull);
      expect(plank.toMap().containsKey('enduranceDurationSeconds'), isFalse);

      // Speed attempt
      final speed = AssessmentResult(
        id: 'speed-1',
        userId: 'athlete-1',
        type: 'Speed',
        rawMetric: 4.2,
        metricUnit: 's',
        normalizedScore: 85.0,
        performanceRating: 'Excellent',
        strengthHighlight: 'Acceleration',
        focusArea: 'Drive',
        timestamp: DateTime.now(),
      );
      expect(speed.enduranceDurationSeconds, isNull);
      expect(speed.toMap().containsKey('enduranceDurationSeconds'), isFalse);
    });
  });

  group('AssessmentResultScreen Endurance UI Rendering', () {
    testWidgets('Renders Aerobic Cooper card with VO2 Max and disclaimer', (tester) async {
      final result = AssessmentResult(
        id: 'cooper-test-res',
        userId: 'athlete-101',
        type: 'Endurance',
        rawMetric: 2400.0,
        metricUnit: 'm',
        normalizedScore: 67.0,
        performanceRating: 'Good',
        strengthHighlight: 'High aerobic pacing',
        focusArea: 'Speed reserve',
        timestamp: DateTime(2026, 10, 28, 10, 0),
        timingMethod: 'gps_assisted_cooper_12min',
        protocolNotes: '12-Minute Cooper Aerobic Run/Walk Protocol',
        enduranceProtocol: 'cooper',
        enduranceDistanceMeters: 2400.0,
        enduranceLapCount: 6,
        enduranceEstimatedVo2Max: 42.4,
        endurancePaceMinKm: 5.0,
        sensorDataQuality: 'gpsVerified',
        sensorSampleCount: 15,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: AssessmentResultScreen(result: result),
        ),
      );

      expect(find.text('AEROBIC ENDURANCE & COOPER METRICS'), findsOneWidget);
      expect(find.text('EST. VO2 MAX'), findsOneWidget);
      expect(find.text('42.4'), findsOneWidget);
      expect(find.text('2400 m'), findsOneWidget);
      expect(find.text('5:00 /km'), findsOneWidget);
      expect(find.text('6 laps'), findsOneWidget);
      expect(find.textContaining('Estimated VO2 Max is derived via the standard Cooper formula'), findsOneWidget);
    });

    testWidgets('Renders Standard Forearm Plank hold without Cooper card', (tester) async {
      final plankResult = AssessmentResult(
        id: 'plank-test-res',
        userId: 'athlete-101',
        type: 'Endurance',
        rawMetric: 90.0,
        metricUnit: 'seconds',
        normalizedScore: 50.0,
        performanceRating: 'Average',
        strengthHighlight: 'Consistent form',
        focusArea: 'Hip endurance',
        timestamp: DateTime(2026, 10, 28, 10, 0),
        timingMethod: 'timer_assisted_manual_plank',
        protocolNotes: 'Standardized Forearm Plank Hold to loss of posture',
        enduranceProtocol: 'plank',
      );

      await tester.pumpWidget(
        MaterialApp(
          home: AssessmentResultScreen(result: plankResult),
        ),
      );

      expect(find.text('AEROBIC ENDURANCE & COOPER METRICS'), findsNothing);
      expect(find.text('Raw Performance Metric: 90.0 seconds'), findsOneWidget);
      expect(find.textContaining('Standardized Forearm Plank Hold'), findsOneWidget);
    });
  });

  // ─────────────────────────────────────────────────────────────────────────
  // F2 boundary tests — Cooper 12-minute minimum duration enforcement
  // These tests exercise AssessmentResult model logic to confirm that:
  //   - 719-second Cooper results are treated as Incomplete
  //   - 720-second Cooper results are treated as complete and eligible
  //   - Plank is not affected regardless of duration
  // ─────────────────────────────────────────────────────────────────────────
  group('F2: Cooper 12-minute minimum duration boundary (AssessmentResult)', () {
    // Helper that builds a Cooper result with explicit performanceRating/score.
    AssessmentResult buildCooperResult({
      required double durationSec,
      required String performanceRating,
      required double normalizedScore,
      double distanceMeters = 1800.0,
    }) {
      return AssessmentResult(
        id: 'cooper-boundary-${durationSec.toStringAsFixed(0)}',
        userId: 'athlete-boundary',
        type: 'Endurance',
        rawMetric: distanceMeters,
        metricUnit: 'm',
        normalizedScore: normalizedScore,
        performanceRating: performanceRating,
        strengthHighlight: 'Boundary test',
        focusArea: 'Duration enforcement',
        timestamp: DateTime(2026, 11, 1),
        timingMethod: 'gps_assisted_cooper_12min',
        enduranceProtocol: 'cooper',
        enduranceDistanceMeters: distanceMeters,
        enduranceDurationSeconds: durationSec,
      );
    }

    test('719 s Cooper: Incomplete rating → isIncomplete = true', () {
      final result = buildCooperResult(
        durationSec: 719.0,
        performanceRating: 'Incomplete',
        normalizedScore: 0.0,
      );
      expect(result.isIncomplete, isTrue,
          reason: 'performanceRating == Incomplete must trigger isIncomplete');
      expect(result.normalizedScore, 0.0);
      expect(result.enduranceDurationSeconds, 719.0);
      // Actual distance is preserved for diagnostic review.
      expect(result.rawMetric, 1800.0);
    });

    test('719 s Cooper: isEligibleForOfficialAnalytics = false', () {
      final result = buildCooperResult(
        durationSec: 719.0,
        performanceRating: 'Incomplete',
        normalizedScore: 0.0,
      );
      expect(result.isEligibleForOfficialAnalytics, isFalse,
          reason: 'Incomplete Cooper must not enter official analytics');
    });

    test('720 s Cooper: complete rating → isIncomplete = false, eligible = true', () {
      final result = buildCooperResult(
        durationSec: 720.0,
        performanceRating: 'Average',
        normalizedScore: 45.0,
      );
      expect(result.isIncomplete, isFalse);
      expect(result.isEligibleForOfficialAnalytics, isTrue,
          reason: 'Full 12-min Cooper must be eligible');
      expect(result.enduranceDurationSeconds, 720.0);
    });

    test('Plank hold at any duration is not affected by Cooper 720 s rule', () {
      // A 60 s plank should be complete and eligible regardless of Cooper logic.
      final plank = AssessmentResult(
        id: 'plank-boundary',
        userId: 'athlete-boundary',
        type: 'Endurance',
        rawMetric: 60.0,
        metricUnit: 's',
        normalizedScore: 40.0,
        performanceRating: 'Average',
        strengthHighlight: 'Plank hold',
        focusArea: 'Core',
        timestamp: DateTime(2026, 11, 1),
        timingMethod: 'timer_assisted_manual_plank',
        enduranceProtocol: 'plank',
      );
      expect(plank.isIncomplete, isFalse,
          reason: 'Plank must not be affected by Cooper duration enforcement');
      expect(plank.isEligibleForOfficialAnalytics, isTrue);
    });

    test('EnduranceService: stopCollection at 719 s marks insufficientDuration only if distance < 400m', () {
      // The service itself does not enforce 720 s — that is _finishTest()'s job.
      // At 719 s with sufficient distance, the service returns a non-incomplete quality.
      final service = EnduranceService();
      service.startCooper();
      service.recordLap(); // 400m lap
      final summary = service.stopCollection(durationSeconds: 719.0);
      // Distance = 400m >= 400m threshold, duration = 719 >= 180s → NOT insufficientDuration
      expect(summary.dataQuality, isNot(EnduranceDataQuality.insufficientDuration),
          reason: 'Service does not enforce 720 s; UI layer handles the guard');
      expect(summary.distanceMeters, 400.0);
      service.dispose();
    });

    test('EnduranceService: stopCollection at 720 s with 2400m returns gps-eligible summary', () {
      final service = EnduranceService();
      service.startCooper();
      for (int i = 0; i < 6; i++) {
        service.recordLap(); // 6 × 400m = 2400m
      }
      final summary = service.stopCollection(durationSeconds: 720.0);
      expect(summary.dataQuality, EnduranceDataQuality.manualTrackLaps);
      expect(summary.distanceMeters, 2400.0);
      expect(summary.timingMethod, 'manual_track_cooper_12min');
      service.dispose();
    });

    testWidgets('AssessmentInstructionsScreen syncs header and steps between Plank and Cooper', (tester) async {
      final testData = {
        'type': 'Endurance',
        'title': '❤️ Forearm Plank Hold',
        'subtitle': 'Timer-assisted core isometric endurance hold to loss of posture',
        'icon': Icons.favorite_rounded,
        'color': const Color(0xFFEF4444),
        'metricUnit': 'seconds',
        'difficulty': 'Core Endurance',
        'duration': '2 - 5 mins',
        'target': 'Plank Hold',
      };

      await tester.pumpWidget(
        MaterialApp(
          home: AssessmentInstructionsScreen(testData: testData),
        ),
      );
      await tester.pumpAndSettle();

      // 1. Initial state defaults to Plank
      expect(find.text('❤️ Forearm Plank Hold'), findsOneWidget);
      expect(find.text('Estimated Duration: 2 - 5 mins'), findsOneWidget);
      expect(find.text('Forearm Plank Setup'), findsOneWidget);

      // 2. Tap Cooper Run protocol card
      await tester.tap(find.text('12-Min Cooper Run'));
      await tester.pumpAndSettle();

      // 3. Header, duration, and steps now display Cooper
      expect(find.text('🏃 12-Min Cooper Aerobic Run'), findsOneWidget);
      expect(find.text('Estimated Duration: 12 mins'), findsOneWidget);
      expect(find.text('Mark 400m Track or Open Flat Course'), findsOneWidget);

      // 4. Tap Forearm Plank again to verify bidirectional switching
      await tester.tap(find.text('Forearm Plank'));
      await tester.pumpAndSettle();

      expect(find.text('❤️ Forearm Plank Hold'), findsOneWidget);
      expect(find.text('Estimated Duration: 2 - 5 mins'), findsOneWidget);
      expect(find.text('Forearm Plank Setup'), findsOneWidget);
    });

    testWidgets('AssessmentInstructionsScreen initializes directly to Cooper when specified in testData', (tester) async {
      final cooperData = {
        'type': 'Endurance',
        'title': '❤️ Forearm Plank Hold', // initial card title from selection
        'icon': Icons.favorite_rounded,
        'color': const Color(0xFFEF4444),
        'metricUnit': 'seconds',
        'duration': '2 - 5 mins',
        'enduranceProtocol': 'cooper',
      };

      await tester.pumpWidget(
        MaterialApp(
          home: AssessmentInstructionsScreen(testData: cooperData),
        ),
      );
      await tester.pumpAndSettle();

      // Should immediately show Cooper Run
      expect(find.text('🏃 12-Min Cooper Aerobic Run'), findsOneWidget);
      expect(find.text('Estimated Duration: 12 mins'), findsOneWidget);
      expect(find.text('Mark 400m Track or Open Flat Course'), findsOneWidget);
    });
  });
}
