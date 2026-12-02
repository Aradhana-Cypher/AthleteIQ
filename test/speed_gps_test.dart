import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:athlete_iq/core/services/speed_location_service.dart';
import 'package:athlete_iq/models/assessment_result.dart';
import 'package:athlete_iq/features/assessment/assessment_result_screen.dart';

// ---------------------------------------------------------------------------
// Thin helper that mirrors the permission-routing logic extracted from
// _checkGpsPermissionAndStart / _showGpsPermissionBlockedDialog so we can
// exercise each branch without platform calls or UI.
// ---------------------------------------------------------------------------

/// Describes the action the UI should take for a given [LocationPermissionStatus].
enum GpsPermissionAction {
  startCollection,
  showRetryDialog,
  openAppSettings,
  openLocationSettings,
}

GpsPermissionAction resolveGpsPermissionAction(LocationPermissionStatus status) {
  switch (status) {
    case LocationPermissionStatus.granted:
      return GpsPermissionAction.startCollection;
    case LocationPermissionStatus.denied:
    case LocationPermissionStatus.error:
      return GpsPermissionAction.showRetryDialog;
    case LocationPermissionStatus.deniedForever:
      return GpsPermissionAction.openAppSettings;
    case LocationPermissionStatus.serviceDisabled:
      return GpsPermissionAction.openLocationSettings;
  }
}

void main() {
  group('SpeedLocationService Haversine Distance & Math', () {
    test('Zero displacement when start and end coordinates are identical', () {
      final distance = SpeedLocationService.calculateHaversineDistance(
        12.971600,
        77.594600,
        12.971600,
        77.594600,
      );
      expect(distance, closeTo(0.0, 0.001));
    });

    test('Calculates expected ~30m straight-line sprint displacement accurately', () {
      // 1 degree latitude ~ 111,320m. A 30m shift north corresponds to ~0.000270 degrees
      const latStart = 12.971600;
      const lonStart = 77.594600;
      const latEnd = 12.971870;
      const lonEnd = 77.594600;

      final distance = SpeedLocationService.calculateHaversineDistance(
        latStart,
        lonStart,
        latEnd,
        lonEnd,
      );

      expect(distance, closeTo(30.0, 0.5));
    });
  });

  group('SpeedLocationService Summary & Data Quality Filtering', () {
    test('Classifies clean 30m sprint trajectory as plausibleTrajectory', () {
      final now = DateTime.now();
      // 4 points spaced along a 30m sprint path over 4.2 seconds
      final points = [
        SpeedLocationPoint(
          latitude: 12.971600,
          longitude: 77.594600,
          accuracy: 4.0,
          speed: 0.0,
          timestamp: now,
        ),
        SpeedLocationPoint(
          latitude: 12.971690,
          longitude: 77.594600,
          accuracy: 4.2,
          speed: 5.5,
          timestamp: now.add(const Duration(seconds: 1)),
        ),
        SpeedLocationPoint(
          latitude: 12.971780,
          longitude: 77.594600,
          accuracy: 4.1,
          speed: 7.8,
          timestamp: now.add(const Duration(seconds: 2)),
        ),
        SpeedLocationPoint(
          latitude: 12.971870,
          longitude: 77.594600,
          accuracy: 4.5,
          speed: 8.2,
          timestamp: now.add(const Duration(milliseconds: 4200)),
        ),
      ];

      final summary = SpeedLocationService.computeSummary(
        points: points,
        durationSeconds: 4.20,
      );

      expect(summary.dataQuality, SpeedLocationDataQuality.plausibleTrajectory);
      expect(summary.hasUsableGpsData, isTrue);
      expect(summary.timingMethod, 'gps_assisted_runner_30m');
      expect(summary.netDisplacementMeters, closeTo(30.0, 0.5));
      expect(summary.meanAccuracyMeters, closeTo(4.2, 0.2));
      expect(summary.averageGpsSpeedMs, closeTo(7.14, 0.2));
      expect(summary.maxInstantSpeedMs, 8.2);
    });

    test('Rejects poor horizontal accuracy (>8.0m) as unreliableSignal', () {
      final now = DateTime.now();
      final poorAccuracyPoints = [
        SpeedLocationPoint(
          latitude: 12.971600,
          longitude: 77.594600,
          accuracy: 14.0,
          timestamp: now,
        ),
        SpeedLocationPoint(
          latitude: 12.971735,
          longitude: 77.594600,
          accuracy: 16.5,
          timestamp: now.add(const Duration(seconds: 2)),
        ),
        SpeedLocationPoint(
          latitude: 12.971870,
          longitude: 77.594600,
          accuracy: 15.0,
          timestamp: now.add(const Duration(seconds: 4)),
        ),
      ];

      final summary = SpeedLocationService.computeSummary(
        points: poorAccuracyPoints,
        durationSeconds: 4.0,
      );

      expect(summary.dataQuality, SpeedLocationDataQuality.unreliableSignal);
      expect(summary.hasUsableGpsData, isFalse);
      expect(summary.timingMethod, 'runner_self_timed_30m');
    });

    test('Rejects fewer than 3 GPS fixes as insufficientSamples', () {
      final now = DateTime.now();
      final twoPoints = [
        SpeedLocationPoint(
          latitude: 12.971600,
          longitude: 77.594600,
          accuracy: 3.5,
          timestamp: now,
        ),
        SpeedLocationPoint(
          latitude: 12.971870,
          longitude: 77.594600,
          accuracy: 3.5,
          timestamp: now.add(const Duration(seconds: 4)),
        ),
      ];

      final summary = SpeedLocationService.computeSummary(
        points: twoPoints,
        durationSeconds: 4.0,
      );

      expect(summary.dataQuality, SpeedLocationDataQuality.insufficientSamples);
      expect(summary.hasUsableGpsData, isFalse);
      expect(summary.timingMethod, 'runner_self_timed_30m');
    });

    test('Rejects stationary/insufficient displacement (<10m) as implausibleDisplacement', () {
      final now = DateTime.now();
      // Athlete stood still or GPS barely drifted 3 meters
      final stationaryPoints = [
        SpeedLocationPoint(
          latitude: 12.971600,
          longitude: 77.594600,
          accuracy: 3.0,
          timestamp: now,
        ),
        SpeedLocationPoint(
          latitude: 12.971610,
          longitude: 77.594600,
          accuracy: 3.0,
          timestamp: now.add(const Duration(seconds: 2)),
        ),
        SpeedLocationPoint(
          latitude: 12.971620,
          longitude: 77.594600,
          accuracy: 3.0,
          timestamp: now.add(const Duration(seconds: 4)),
        ),
      ];

      final summary = SpeedLocationService.computeSummary(
        points: stationaryPoints,
        durationSeconds: 4.0,
      );

      expect(summary.dataQuality, SpeedLocationDataQuality.implausibleDisplacement);
      expect(summary.hasUsableGpsData, isFalse);
      expect(summary.timingMethod, 'runner_self_timed_30m');
    });

    test('Rejects impossible displacement (>60m in 4s) as implausibleDisplacement', () {
      final now = DateTime.now();
      // Displacement of ~100m in 4 seconds (~25 m/s, exceeds sprint physics)
      final teleportPoints = [
        SpeedLocationPoint(
          latitude: 12.971600,
          longitude: 77.594600,
          accuracy: 4.0,
          timestamp: now,
        ),
        SpeedLocationPoint(
          latitude: 12.972000,
          longitude: 77.594600,
          accuracy: 4.0,
          timestamp: now.add(const Duration(seconds: 2)),
        ),
        SpeedLocationPoint(
          latitude: 12.972500,
          longitude: 77.594600,
          accuracy: 4.0,
          timestamp: now.add(const Duration(seconds: 4)),
        ),
      ];

      final summary = SpeedLocationService.computeSummary(
        points: teleportPoints,
        durationSeconds: 4.0,
      );

      expect(summary.dataQuality, SpeedLocationDataQuality.implausibleDisplacement);
      expect(summary.hasUsableGpsData, isFalse);
    });

    test('Empty points list classifies as insufficientSamples with zero metrics', () {
      final summary = SpeedLocationService.computeSummary(
        points: [],
        durationSeconds: 4.5,
      );

      expect(summary.dataQuality, SpeedLocationDataQuality.insufficientSamples);
      expect(summary.hasUsableGpsData, isFalse);
      expect(summary.sampleCount, 0);
      expect(summary.netDisplacementMeters, 0.0);
    });
  });

  group('SpeedLocationService Live Lifecycle & Stream Ingestion', () {
    test('Collects from injected position stream and computes summary', () async {
      final positionController = StreamController<Position>();
      final service = SpeedLocationService(
        customPositionStream: positionController.stream,
      );

      await service.startCollection();
      expect(service.isCollecting, isTrue);

      final now = DateTime.now();
      positionController.add(Position(
        latitude: 12.971600,
        longitude: 77.594600,
        timestamp: now,
        accuracy: 4.0,
        altitude: 900.0,
        altitudeAccuracy: 1.0,
        heading: 0.0,
        headingAccuracy: 1.0,
        speed: 0.0,
        speedAccuracy: 0.5,
      ));

      positionController.add(Position(
        latitude: 12.971735,
        longitude: 77.594600,
        timestamp: now.add(const Duration(seconds: 2)),
        accuracy: 4.2,
        altitude: 900.0,
        altitudeAccuracy: 1.0,
        heading: 0.0,
        headingAccuracy: 1.0,
        speed: 6.0,
        speedAccuracy: 0.5,
      ));

      positionController.add(Position(
        latitude: 12.971870,
        longitude: 77.594600,
        timestamp: now.add(const Duration(seconds: 4)),
        accuracy: 4.5,
        altitude: 900.0,
        altitudeAccuracy: 1.0,
        heading: 0.0,
        headingAccuracy: 1.0,
        speed: 8.0,
        speedAccuracy: 0.5,
      ));

      await Future<void>.delayed(const Duration(milliseconds: 25));

      final summary = service.stopCollection(durationSeconds: 4.0);

      expect(summary.sampleCount, 3);
      expect(summary.dataQuality, SpeedLocationDataQuality.plausibleTrajectory);
      expect(summary.hasUsableGpsData, isTrue);
      expect(service.isCollecting, isFalse);

      service.dispose();
      await positionController.close();
    });

    test('Stream error handled gracefully without throwing', () async {
      final positionController = StreamController<Position>();
      final service = SpeedLocationService(
        customPositionStream: positionController.stream,
      );

      await service.startCollection();

      positionController.add(Position(
        latitude: 12.971600,
        longitude: 77.594600,
        timestamp: DateTime.now(),
        accuracy: 4.0,
        altitude: 900.0,
        altitudeAccuracy: 1.0,
        heading: 0.0,
        headingAccuracy: 1.0,
        speed: 0.0,
        speedAccuracy: 0.5,
      ));

      positionController.addError(Exception('GPS satellite lost lock'));
      await Future<void>.delayed(const Duration(milliseconds: 20));

      final summary = service.stopCollection(durationSeconds: 2.0);
      expect(summary.sampleCount, 1);
      expect(summary.dataQuality, SpeedLocationDataQuality.insufficientSamples);
      expect(summary.hasUsableGpsData, isFalse);

      service.dispose();
      await positionController.close();
    });

    test('Cancel clears collection buffers immediately', () async {
      final positionController = StreamController<Position>();
      final service = SpeedLocationService(
        customPositionStream: positionController.stream,
      );

      await service.startCollection();
      positionController.add(Position(
        latitude: 12.971600,
        longitude: 77.594600,
        timestamp: DateTime.now(),
        accuracy: 4.0,
        altitude: 900.0,
        altitudeAccuracy: 1.0,
        heading: 0.0,
        headingAccuracy: 1.0,
        speed: 0.0,
        speedAccuracy: 0.5,
      ));
      await Future<void>.delayed(const Duration(milliseconds: 10));

      service.cancel();
      expect(service.isCollecting, isFalse);

      final summary = service.stopCollection(durationSeconds: 4.0);
      expect(summary.sampleCount, 0);

      service.dispose();
      await positionController.close();
    });
  });

  group('AssessmentResult Model GPS Serialization Compatibility', () {
    test('Serializes and deserializes full GPS metadata fields', () {
      final result = AssessmentResult(
        id: 'spd_gps_1',
        userId: 'u_gps',
        type: 'Speed',
        rawMetric: 4.15,
        metricUnit: 'seconds',
        normalizedScore: 92,
        performanceRating: 'Excellent',
        strengthHighlight: 'High drive phase acceleration',
        focusArea: 'Top-end sprint mechanics',
        timestamp: DateTime(2026, 10, 28, 11, 0),
        timingMethod: 'gps_assisted_runner_30m',
        protocolNotes: '30m Sprint Protocol (GPS-Assisted Experimental)',
        gpsDistanceMeters: 30.2,
        gpsMeanAccuracyM: 4.5,
        gpsSampleCount: 4,
        gpsDataQuality: 'plausibleTrajectory',
        gpsAverageSpeedMs: 7.28,
      );

      final map = result.toMap();
      expect(map['gpsDistanceMeters'], 30.2);
      expect(map['gpsMeanAccuracyM'], 4.5);
      expect(map['gpsSampleCount'], 4);
      expect(map['gpsDataQuality'], 'plausibleTrajectory');
      expect(map['gpsAverageSpeedMs'], 7.28);

      final deserialized = AssessmentResult.fromMap(map, 'spd_gps_1');
      expect(deserialized.gpsDistanceMeters, 30.2);
      expect(deserialized.gpsMeanAccuracyM, 4.5);
      expect(deserialized.gpsSampleCount, 4);
      expect(deserialized.gpsDataQuality, 'plausibleTrajectory');
      expect(deserialized.gpsAverageSpeedMs, 7.28);
    });

    test('Backward compatibility: preserves legacy records without GPS fields', () {
      final legacyMap = <String, dynamic>{
        'userId': 'legacy_user',
        'type': 'Speed',
        'rawMetric': 4.50,
        'metricUnit': 'seconds',
        'normalizedScore': 85,
        'performanceRating': 'Good',
        'strengthHighlight': 'Sprint drive phase',
        'focusArea': 'Top-end speed',
        'timestamp': DateTime(2026, 10, 28, 10, 0).toIso8601String(),
        'timingMethod': 'coach_stopwatch_30m',
      };

      final deserialized = AssessmentResult.fromMap(legacyMap, 'legacy_spd_doc');
      expect(deserialized.gpsDistanceMeters, isNull);
      expect(deserialized.gpsMeanAccuracyM, isNull);
      expect(deserialized.gpsSampleCount, isNull);
      expect(deserialized.gpsDataQuality, isNull);
      expect(deserialized.gpsAverageSpeedMs, isNull);
    });
  });

  group('AssessmentResultScreen Speed GPS UI Rendering', () {
    testWidgets('Renders GPS displacement and velocity card when GPS data is present', (tester) async {
      final result = AssessmentResult(
        id: 'test_spd_1',
        userId: 'u1',
        type: 'Speed',
        rawMetric: 4.20,
        metricUnit: 'seconds',
        normalizedScore: 90,
        performanceRating: 'Excellent',
        strengthHighlight: 'Great top-end turnover',
        focusArea: 'Block start stance',
        timestamp: DateTime(2026, 10, 28, 11, 0),
        timingMethod: 'gps_assisted_runner_30m',
        protocolNotes: '30m Sprint Protocol (GPS-Assisted Experimental)',
        gpsDistanceMeters: 30.4,
        gpsMeanAccuracyM: 4.2,
        gpsSampleCount: 4,
        gpsDataQuality: 'plausibleTrajectory',
        gpsAverageSpeedMs: 7.24,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: AssessmentResultScreen(result: result),
        ),
      );

      expect(find.text('GPS TRAJECTORY & MOVEMENT METRICS'), findsOneWidget);
      expect(find.text('30.4 m'), findsOneWidget);
      expect(find.text('7.2 m/s'), findsOneWidget);
      expect(find.text('±4.2 m'), findsOneWidget);
      expect(find.textContaining('Plausible Trajectory (Outdoor GPS Verified)'), findsOneWidget);
      expect(find.textContaining('GPS tracking provides an experimental movement indicator'), findsOneWidget);
    });

    testWidgets('Renders fallback card when GPS mode was used but data was inconclusive', (tester) async {
      final result = AssessmentResult(
        id: 'test_spd_2',
        userId: 'u1',
        type: 'Speed',
        rawMetric: 4.60,
        metricUnit: 'seconds',
        normalizedScore: 82,
        performanceRating: 'Good',
        strengthHighlight: 'Solid acceleration',
        focusArea: 'Stride rate',
        timestamp: DateTime(2026, 10, 28, 11, 0),
        timingMethod: 'gps_assisted_runner_30m',
        protocolNotes: '30m Sprint Protocol (Solo Runner • GPS Inconclusive)',
        gpsDistanceMeters: null,
        gpsMeanAccuracyM: null,
        gpsSampleCount: null,
        gpsDataQuality: 'insufficientSamples',
        gpsAverageSpeedMs: null,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: AssessmentResultScreen(result: result),
        ),
      );

      expect(find.text('GPS TRAJECTORY & MOVEMENT METRICS'), findsOneWidget);
      expect(find.textContaining('Manual Solo Timing'), findsOneWidget);
      expect(find.textContaining('GPS tracking provides an experimental movement indicator'), findsOneWidget);
    });

    testWidgets('Does not render GPS card for manual coach-timed sprint', (tester) async {
      final result = AssessmentResult(
        id: 'test_spd_3',
        userId: 'u1',
        type: 'Speed',
        rawMetric: 4.10,
        metricUnit: 'seconds',
        normalizedScore: 92,
        performanceRating: 'Excellent',
        strengthHighlight: 'Great top-end speed',
        focusArea: 'Starting reaction',
        timestamp: DateTime(2026, 10, 28, 11, 0),
        timingMethod: 'coach_stopwatch_30m',
        protocolNotes: '30m Sprint Protocol (Coach-Timed)',
        gpsDistanceMeters: null,
        gpsMeanAccuracyM: null,
        gpsSampleCount: null,
        gpsDataQuality: null,
        gpsAverageSpeedMs: null,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: AssessmentResultScreen(result: result),
        ),
      );

      expect(find.text('GPS TRAJECTORY & MOVEMENT METRICS'), findsNothing);
      expect(find.text('Method: coach_stopwatch_30m • Timer-assisted protocol'), findsOneWidget);
    });
  });

  // ---------------------------------------------------------------------------
  // GPS Permission Pre-check Routing Logic (Milestone 15B)
  // Tests the pure-Dart routing helper that mirrors _checkGpsPermissionAndStart
  // and _showGpsPermissionBlockedDialog.
  //
  // NOTE: These tests verify the logical routing distinction between application
  // settings (for app-level permission grant) and device location settings (for
  // hardware GPS activation). They do NOT assert actual Android OS activity
  // transitions or intent launches, which require physical device testing.
  // ---------------------------------------------------------------------------

  // ---------------------------------------------------------------------------
  // 400m GPS Cumulative Path Distance (Batch 2A)
  // Tests the 400m-specific computeSummary path: accuracy filter, jitter filter,
  // jump rejection, duration boundaries, and closed-oval track calculation.
  // ---------------------------------------------------------------------------

  group('SpeedLocationService 400m Cumulative Path Distance', () {
    /// Helper: builds a realistic 400m stadium oval track route.
    /// Simulates a standard running track with two straightaways and two semicircular turns.
    /// Generates a near-closed loop where start and finish are within [finishOffsetMeters] (<5m)
    /// but cumulative distance along waypoints is approximately [targetMeters].
    List<SpeedLocationPoint> _buildOvalTrack({
      required int totalFixes,
      required double targetMeters,
      required double accuracyM,
      required Duration totalDuration,
      double finishOffsetMeters = 1.5,
    }) {
      const baseLat = 12.971600;
      const baseLon = 77.594600;
      const earthRadiusMeters = 6371000.0;

      // Standard 400m running track dimensions:
      // Two straights of length L = 84.39m, two turns of radius R = 36.5m.
      // Nominal perimeter = 2 * L + 2 * pi * R ≈ 398.12m.
      const standardL = 84.39;
      const standardR = 36.5;
      final standardPerimeter = 2 * standardL + 2 * math.pi * standardR;
      final scale = targetMeters / standardPerimeter;
      final l = standardL * scale;
      final r = standardR * scale;
      final halfTurnDist = math.pi * r;

      final now = DateTime.now();
      final fixes = <SpeedLocationPoint>[];

      // To represent a realistic near-closed loop (start ≈ finish),
      // the runner covers (targetMeters - finishOffsetMeters) across fixes,
      // ending within finishOffsetMeters of the starting point.
      final actualDistanceCovered = targetMeters - finishOffsetMeters;

      for (int i = 0; i < totalFixes; i++) {
        final progress = totalFixes > 1 ? (i / (totalFixes - 1)) : 0.0;
        final d = actualDistanceCovered * progress;

        double x = 0.0;
        double y = 0.0;

        if (d <= l) {
          // Bottom straight: moving east from (0, 0) to (l, 0)
          x = d;
          y = 0.0;
        } else if (d <= l + halfTurnDist) {
          // East turn: semicircle centered at (l, r) from angle -pi/2 to pi/2
          final arc = d - l;
          final theta = -math.pi / 2 + (arc / r);
          x = l + r * math.cos(theta);
          y = r + r * math.sin(theta);
        } else if (d <= 2 * l + halfTurnDist) {
          // Top straight: moving west from (l, 2r) to (0, 2r)
          final straightD = d - (l + halfTurnDist);
          x = l - straightD;
          y = 2 * r;
        } else {
          // West turn: semicircle centered at (0, r) from angle pi/2 to 3*pi/2
          final arc = d - (2 * l + halfTurnDist);
          final theta = math.pi / 2 + (arc / r);
          x = r * math.cos(theta);
          y = r + r * math.sin(theta);
        }

        // Convert local Cartesian meters to GPS coordinates
        final lat = baseLat + (y / earthRadiusMeters) * (180.0 / math.pi);
        final lon = baseLon +
            (x / (earthRadiusMeters * math.cos(baseLat * (math.pi / 180.0)))) *
                (180.0 / math.pi);

        fixes.add(SpeedLocationPoint(
          latitude: lat,
          longitude: lon,
          accuracy: accuracyM,
          speed: 6.7,
          timestamp: now.add(
            Duration(
              milliseconds: totalFixes > 1
                  ? (totalDuration.inMilliseconds * i / (totalFixes - 1)).round()
                  : 0,
            ),
          ),
        ));
      }
      return fixes;
    }

    test(
        'Closed oval track (start ≈ finish, cumulative ~400m) yields plausibleTrajectory',
        () {
      // 60 fixes at 1 Hz over 60 s; cumulative path ≈ 400m;
      // start and end coordinates are nearly identical (oval oval).
      final points = _buildOvalTrack(
        totalFixes: 60,
        targetMeters: 400.0,
        accuracyM: 7.0,
        totalDuration: const Duration(seconds: 60),
      );

      final summary = SpeedLocationService.computeSummary(
        points: points,
        durationSeconds: 60.0,
        targetDistance: '400m',
      );

      expect(summary.dataQuality, SpeedLocationDataQuality.plausibleTrajectory);
      expect(summary.hasUsableGpsData, isTrue);
      expect(summary.timingMethod, 'gps_assisted_runner_400m');
      // netDisplacement should be near zero (oval)
      expect(summary.netDisplacementMeters, lessThan(5.0));
      // pathDistanceMeters should be close to 400m
      expect(summary.pathDistanceMeters, closeTo(400.0, 30.0));
    });

    test('Jitter points with delta < 1.0m are excluded from cumulative distance',
        () {
      const baseLat = 12.971600;
      const baseLon = 77.594600;
      final now = DateTime.now();

      // 25 real points giving ~5m each = ~120m legitimate movement
      // interspersed with jitter points moving only 0.3m
      final points = <SpeedLocationPoint>[];
      double lat = baseLat;
      // 0.3m in degrees
      const jitterDeg = 0.3 / 111320.0;
      // 5m in degrees
      const realStepDeg = 5.0 / 111320.0;

      for (int i = 0; i < 25; i++) {
        lat += realStepDeg;
        points.add(SpeedLocationPoint(
          latitude: lat,
          longitude: baseLon,
          accuracy: 5.0,
          speed: 4.0,
          timestamp: now.add(Duration(seconds: i * 2)),
        ));
        // Add a jitter point barely moving
        points.add(SpeedLocationPoint(
          latitude: lat + jitterDeg,
          longitude: baseLon,
          accuracy: 5.0,
          speed: 0.2,
          timestamp: now.add(Duration(seconds: i * 2 + 1)),
        ));
      }

      // Total real path ≈ 100m — should show implausibleDisplacement (< 360m)
      // but should NOT count jitter points
      final summary = SpeedLocationService.computeSummary(
        points: points,
        durationSeconds: 65.0,
        targetDistance: '400m',
      );

      // pathDistanceMeters should be close to 100m (only the real steps counted)
      // and jitter (0.3m) should not have been added
      expect(summary.pathDistanceMeters, lessThan(200.0));
      // Quality would be implausibleDisplacement because 100m < 360m
      expect(
          summary.dataQuality, SpeedLocationDataQuality.implausibleDisplacement);
    });

    test('Unrealistic GPS jump > 25.0m between consecutive fixes is rejected', () {
      const baseLat = 12.971600;
      const baseLon = 77.594600;
      final now = DateTime.now();

      // Build a route that would be ~400m if we include the jumps,
      // but only ~100m after rejecting jumps > 25m.
      final points = <SpeedLocationPoint>[];
      double lat = baseLat;
      const smallStepDeg = 5.0 / 111320.0; // 5m step — valid
      const bigJumpDeg = 30.0 / 111320.0; // 30m jump — invalid

      for (int i = 0; i < 20; i++) {
        lat += smallStepDeg;
        points.add(SpeedLocationPoint(
          latitude: lat,
          longitude: baseLon,
          accuracy: 6.0,
          speed: 4.0,
          timestamp: now.add(Duration(seconds: i * 3)),
        ));
        // Insert an unrealistic jump every 4 points
        if (i % 4 == 3) {
          lat += bigJumpDeg;
          points.add(SpeedLocationPoint(
            latitude: lat,
            longitude: baseLon,
            accuracy: 6.0,
            speed: 30.0,
            timestamp: now.add(Duration(seconds: i * 3 + 1)),
          ));
          // Snap back so subsequent valid steps continue from previous valid
          lat -= bigJumpDeg;
        }
      }

      final summary = SpeedLocationService.computeSummary(
        points: points,
        durationSeconds: 65.0,
        targetDistance: '400m',
      );

      // Jumps > 25m are rejected, so pathDistanceMeters should be < 360m
      expect(summary.pathDistanceMeters, lessThan(360.0));
      expect(
          summary.dataQuality, SpeedLocationDataQuality.implausibleDisplacement);
    });

    test('Duration < 42.0s produces implausibleDisplacement quality', () {
      final points = _buildOvalTrack(
        totalFixes: 60,
        targetMeters: 400.0,
        accuracyM: 7.0,
        totalDuration: const Duration(seconds: 38),
      );

      final summary = SpeedLocationService.computeSummary(
        points: points,
        durationSeconds: 38.0, // below 42s minimum
        targetDistance: '400m',
      );

      expect(
          summary.dataQuality, SpeedLocationDataQuality.implausibleDisplacement);
      expect(summary.hasUsableGpsData, isFalse);
      expect(summary.timingMethod, 'runner_self_timed_400m');
    });

    test('Duration > 180.0s produces implausibleDisplacement quality', () {
      final points = _buildOvalTrack(
        totalFixes: 60,
        targetMeters: 400.0,
        accuracyM: 7.0,
        totalDuration: const Duration(seconds: 185),
      );

      final summary = SpeedLocationService.computeSummary(
        points: points,
        durationSeconds: 185.0, // above 180s maximum
        targetDistance: '400m',
      );

      expect(
          summary.dataQuality, SpeedLocationDataQuality.implausibleDisplacement);
      expect(summary.hasUsableGpsData, isFalse);
      expect(summary.timingMethod, 'runner_self_timed_400m');
    });

    test('Poor accuracy > 15.0m yields unreliableSignal for 400m', () {
      final points = _buildOvalTrack(
        totalFixes: 60,
        targetMeters: 400.0,
        accuracyM: 18.0, // all fixes have poor accuracy
        totalDuration: const Duration(seconds: 60),
      );

      final summary = SpeedLocationService.computeSummary(
        points: points,
        durationSeconds: 60.0,
        targetDistance: '400m',
      );

      // Mean accuracy > 15m → unreliableSignal
      expect(summary.dataQuality, SpeedLocationDataQuality.unreliableSignal);
      expect(summary.hasUsableGpsData, isFalse);
      expect(summary.timingMethod, 'runner_self_timed_400m');
    });

    test('Fewer than 5 GPS fixes yields insufficientSamples for 400m', () {
      final now = DateTime.now();
      final tooFewPoints = List.generate(
        4,
        (i) => SpeedLocationPoint(
          latitude: 12.971600 + i * 10.0 / 111320.0,
          longitude: 77.594600,
          accuracy: 5.0,
          speed: 4.0,
          timestamp: now.add(Duration(seconds: i * 15)),
        ),
      );

      final summary = SpeedLocationService.computeSummary(
        points: tooFewPoints,
        durationSeconds: 60.0,
        targetDistance: '400m',
      );

      expect(summary.dataQuality, SpeedLocationDataQuality.insufficientSamples);
      expect(summary.hasUsableGpsData, isFalse);
      expect(summary.timingMethod, 'runner_self_timed_400m');
    });

    test('Empty 400m point list yields insufficientSamples', () {
      final summary = SpeedLocationService.computeSummary(
        points: [],
        durationSeconds: 60.0,
        targetDistance: '400m',
      );

      expect(summary.dataQuality, SpeedLocationDataQuality.insufficientSamples);
      expect(summary.hasUsableGpsData, isFalse);
      expect(summary.timingMethod, 'runner_self_timed_400m');
    });

    test(
        'Rejects non-positive timestamp intervals and does not accumulate corrupted fixes',
        () {
      final now = DateTime.now();
      const baseLat = 12.971600;
      const baseLon = 77.594600;

      // 20 valid fixes spaced normally + 2 fixes with non-positive intervals
      final points = <SpeedLocationPoint>[];
      for (int i = 0; i < 20; i++) {
        points.add(SpeedLocationPoint(
          latitude: baseLat + (i * 15.0 / 111320.0),
          longitude: baseLon,
          accuracy: 5.0,
          speed: 6.0,
          timestamp: now.add(Duration(seconds: i * 3)),
        ));

        // Insert duplicate timestamp fix (delta t = 0)
        if (i == 3) {
          points.add(SpeedLocationPoint(
            latitude: baseLat + ((i + 1) * 15.0 / 111320.0),
            longitude: baseLon,
            accuracy: 5.0,
            speed: 6.0,
            timestamp: now.add(Duration(seconds: i * 3)), // duplicate!
          ));
        }

        // Insert backwards timestamp fix (delta t < 0)
        if (i == 7) {
          points.add(SpeedLocationPoint(
            latitude: baseLat + ((i + 1) * 15.0 / 111320.0),
            longitude: baseLon,
            accuracy: 5.0,
            speed: 6.0,
            timestamp: now.add(Duration(seconds: i * 3 - 2)), // backwards!
          ));
        }
      }

      final summary = SpeedLocationService.computeSummary(
        points: points,
        durationSeconds: 60.0,
        targetDistance: '400m',
      );

      // Total raw points = 22, but the 2 corrupted timestamp points must be rejected
      expect(summary.sampleCount, 20);
    });

    test(
        'Rejected jump followed by valid movement resets anchor and tracks subsequent fixes',
        () {
      final now = DateTime.now();
      const baseLat = 12.971600;
      const baseLon = 77.594600;
      const meterDeg = 1.0 / 111320.0;

      final points = <SpeedLocationPoint>[];

      // Fixes 0..4: 5 valid fixes moving 10m every second (total ~40m)
      for (int i = 0; i < 5; i++) {
        points.add(SpeedLocationPoint(
          latitude: baseLat + (i * 10.0 * meterDeg),
          longitude: baseLon,
          accuracy: 5.0,
          speed: 10.0,
          timestamp: now.add(Duration(seconds: i)),
        ));
      }

      // Fix 5: Unrealistic GPS jump 80m north (jump > 25m)
      points.add(SpeedLocationPoint(
        latitude: baseLat + (40.0 + 80.0) * meterDeg,
        longitude: baseLon,
        accuracy: 5.0,
        speed: 10.0,
        timestamp: now.add(const Duration(seconds: 5)),
      ));

      // Fixes 6..15: 10 valid fixes moving 10m every second from the relocated position
      // Distance from candidate is 10m per fix (valid!), but distance from initial anchor would be >80m
      for (int i = 0; i < 10; i++) {
        points.add(SpeedLocationPoint(
          latitude: baseLat + (120.0 + (i + 1) * 10.0) * meterDeg,
          longitude: baseLon,
          accuracy: 5.0,
          speed: 10.0,
          timestamp: now.add(Duration(seconds: 6 + i)),
        ));
      }

      final summary = SpeedLocationService.computeSummary(
        points: points,
        durationSeconds: 60.0,
        targetDistance: '400m',
      );

      // Anchor reset: fixes after the jump are accepted rather than rejected against the stale anchor.
      // 5 initial fixes + jumpCandidate + 10 relocated fixes = 16 accepted fixes.
      expect(summary.sampleCount, 16);

      // Cumulative distance: 40m initial + 100m relocated (10 steps of 10m) = ~140m.
      // The 80m jump gap must NOT be added to cumulative distance!
      expect(summary.pathDistanceMeters, closeTo(140.0, 5.0));
      expect(summary.pathDistanceMeters, lessThan(160.0));
    });

    test(
        'Mixed accuracy fixes: noisy fixes (>15m) are excluded from sampleCount and meanAccuracy',
        () {
      final now = DateTime.now();
      const baseLat = 12.971600;
      const baseLon = 77.594600;
      const meterDeg = 1.0 / 111320.0;

      final points = <SpeedLocationPoint>[];

      // 15 valid fixes with accuracy 4.0m
      // Interleaved with 5 noisy fixes with accuracy 25.0m
      for (int i = 0; i < 15; i++) {
        points.add(SpeedLocationPoint(
          latitude: baseLat + (i * 10.0 * meterDeg),
          longitude: baseLon,
          accuracy: 4.0,
          speed: 8.0,
          timestamp: now.add(Duration(seconds: i * 2)),
        ));

        if (i < 5) {
          // Add a noisy fix with accuracy 25.0m
          points.add(SpeedLocationPoint(
            latitude: baseLat + (i * 10.0 * meterDeg),
            longitude: baseLon,
            accuracy: 25.0,
            speed: 8.0,
            timestamp: now.add(Duration(seconds: i * 2 + 1)),
          ));
        }
      }

      final summary = SpeedLocationService.computeSummary(
        points: points,
        durationSeconds: 60.0,
        targetDistance: '400m',
      );

      // Only the 15 valid accuracy fixes should be accepted
      expect(summary.sampleCount, 15);
      // Mean accuracy of accepted fixes should be exactly 4.0m, not polluted by 25.0m fixes
      expect(summary.meanAccuracyMeters, 4.0);
    });

    test(
        'Maximum speed filtering: rejects fixes exceeding physical sprint limit and excludes them from maxInstantSpeedMs',
        () {
      final now = DateTime.now();
      const baseLat = 12.971600;
      const baseLon = 77.594600;
      const meterDeg = 1.0 / 111320.0;

      final points = <SpeedLocationPoint>[];

      // 12 valid fixes at normal sprint speed (7.5 m/s)
      for (int i = 0; i < 12; i++) {
        points.add(SpeedLocationPoint(
          latitude: baseLat + (i * 7.5 * meterDeg),
          longitude: baseLon,
          accuracy: 4.0,
          speed: 7.5,
          timestamp: now.add(Duration(seconds: i)),
        ));
      }

      // Add a fix reporting physically impossible vehicle speed (35.0 m/s)
      points.add(SpeedLocationPoint(
        latitude: baseLat + (12 * 7.5 * meterDeg) + (35.0 * meterDeg),
        longitude: baseLon,
        accuracy: 4.0,
        speed: 35.0,
        timestamp: now.add(const Duration(seconds: 12)),
      ));

      final summary = SpeedLocationService.computeSummary(
        points: points,
        durationSeconds: 60.0,
        targetDistance: '400m',
      );

      // The 35.0 m/s fix must be rejected
      expect(summary.sampleCount, 12);
      expect(summary.maxInstantSpeedMs, 7.5);
    });

    test(
        'Defensible minimum accepted fix threshold: 19 fixes yields insufficientSamples, 20 fixes yields plausibleTrajectory',
        () {
      // Test 19 fixes (boundary: 19 < 20)
      final nineteenPoints = _buildOvalTrack(
        totalFixes: 19,
        targetMeters: 400.0,
        accuracyM: 6.0,
        totalDuration: const Duration(seconds: 60),
      );

      final summaryNineteen = SpeedLocationService.computeSummary(
        points: nineteenPoints,
        durationSeconds: 60.0,
        targetDistance: '400m',
      );

      expect(summaryNineteen.sampleCount, 19);
      expect(summaryNineteen.dataQuality,
          SpeedLocationDataQuality.insufficientSamples);
      expect(summaryNineteen.timingMethod, 'runner_self_timed_400m');
      expect(summaryNineteen.hasUsableGpsData, isFalse);

      // Test 20 fixes (boundary: 20 >= 20)
      final twentyPoints = _buildOvalTrack(
        totalFixes: 20,
        targetMeters: 400.0,
        accuracyM: 6.0,
        totalDuration: const Duration(seconds: 60),
      );

      final summaryTwenty = SpeedLocationService.computeSummary(
        points: twentyPoints,
        durationSeconds: 60.0,
        targetDistance: '400m',
      );

      expect(summaryTwenty.sampleCount, 20);
      expect(summaryTwenty.dataQuality,
          SpeedLocationDataQuality.plausibleTrajectory);
      expect(summaryTwenty.timingMethod, 'gps_assisted_runner_400m');
      expect(summaryTwenty.hasUsableGpsData, isTrue);
    });

    test(
        'Regression: Rejected noisy fixes (>15m) making raw mean accuracy >15m do not cause unreliableSignal when accepted fixes have mean accuracy <=15m',
        () {
      // 1. Construct a 400m trajectory with 20 accepted fixes whose mean accuracy is <= 15m (5.0m)
      final validFixes = _buildOvalTrack(
        totalFixes: 20,
        targetMeters: 400.0,
        accuracyM: 5.0,
        totalDuration: const Duration(seconds: 60),
      );

      // 2. Add enough rejected (>15m accuracy) fixes to make the raw mean accuracy exceed 15m:
      // 20 fixes at 5m = 100m total accuracy.
      // 20 noisy fixes at 30m = 600m total accuracy.
      // Raw mean accuracy = 700 / 40 = 17.5m (> 15m).
      final allPoints = <SpeedLocationPoint>[];
      final now = DateTime.now();
      for (int i = 0; i < validFixes.length; i++) {
        allPoints.add(validFixes[i]);

        // Interleave a noisy fix with accuracy 30.0m (> 15m -> rejected)
        allPoints.add(SpeedLocationPoint(
          latitude: validFixes[i].latitude,
          longitude: validFixes[i].longitude,
          accuracy: 30.0,
          speed: 6.0,
          timestamp: now.add(Duration(seconds: i * 3 + 1)),
        ));
      }

      final summary = SpeedLocationService.computeSummary(
        points: allPoints,
        durationSeconds: 60.0,
        targetDistance: '400m',
      );

      // 3. Verify that the trajectory quality is not unreliableSignal solely because of rejected fixes
      expect(summary.dataQuality, SpeedLocationDataQuality.plausibleTrajectory);
      expect(summary.hasUsableGpsData, isTrue);
      expect(summary.timingMethod, 'gps_assisted_runner_400m');

      // 4. Verify that returned meanAccuracyMeters is calculated from accepted fixes only
      expect(summary.sampleCount, 20);
      expect(summary.meanAccuracyMeters, 5.0);
    });

    // -------------------------------------------------------------------------
    // REGRESSION: existing 30m path must remain completely unchanged
    // -------------------------------------------------------------------------

    test(
        'REGRESSION: existing 30m computeSummary without targetDistance returns plausibleTrajectory unchanged',
        () {
      final now = DateTime.now();
      final points = [
        SpeedLocationPoint(
          latitude: 12.971600,
          longitude: 77.594600,
          accuracy: 4.0,
          speed: 0.0,
          timestamp: now,
        ),
        SpeedLocationPoint(
          latitude: 12.971690,
          longitude: 77.594600,
          accuracy: 4.2,
          speed: 5.5,
          timestamp: now.add(const Duration(seconds: 1)),
        ),
        SpeedLocationPoint(
          latitude: 12.971780,
          longitude: 77.594600,
          accuracy: 4.1,
          speed: 7.8,
          timestamp: now.add(const Duration(seconds: 2)),
        ),
        SpeedLocationPoint(
          latitude: 12.971870,
          longitude: 77.594600,
          accuracy: 4.5,
          speed: 8.2,
          timestamp: now.add(const Duration(milliseconds: 4200)),
        ),
      ];

      // Calling without targetDistance should default to '30m'
      final summary = SpeedLocationService.computeSummary(
        points: points,
        durationSeconds: 4.20,
      );

      expect(summary.dataQuality, SpeedLocationDataQuality.plausibleTrajectory);
      expect(summary.hasUsableGpsData, isTrue);
      expect(summary.timingMethod, 'gps_assisted_runner_30m');
      expect(summary.netDisplacementMeters, closeTo(30.0, 0.5));
    });

    test(
        'REGRESSION: 30m poor accuracy still yields unreliableSignal with default targetDistance',
        () {
      final now = DateTime.now();
      final poorPoints = [
        SpeedLocationPoint(
          latitude: 12.971600,
          longitude: 77.594600,
          accuracy: 14.0,
          timestamp: now,
        ),
        SpeedLocationPoint(
          latitude: 12.971735,
          longitude: 77.594600,
          accuracy: 16.5,
          timestamp: now.add(const Duration(seconds: 2)),
        ),
        SpeedLocationPoint(
          latitude: 12.971870,
          longitude: 77.594600,
          accuracy: 15.0,
          timestamp: now.add(const Duration(seconds: 4)),
        ),
      ];

      final summary = SpeedLocationService.computeSummary(
        points: poorPoints,
        durationSeconds: 4.0,
        // No targetDistance → defaults to '30m'
      );

      expect(summary.dataQuality, SpeedLocationDataQuality.unreliableSignal);
      expect(summary.timingMethod, 'runner_self_timed_30m');
    });
  });

  group('GPS Permission Pre-check Routing (Milestone 15B)', () {
    test('granted → startCollection action', () {
      expect(
        resolveGpsPermissionAction(LocationPermissionStatus.granted),
        GpsPermissionAction.startCollection,
      );
    });

    test('denied → showRetryDialog action', () {
      expect(
        resolveGpsPermissionAction(LocationPermissionStatus.denied),
        GpsPermissionAction.showRetryDialog,
      );
    });

    test('deniedForever → openAppSettings action (AthleteIQ app permissions)', () {
      expect(
        resolveGpsPermissionAction(LocationPermissionStatus.deniedForever),
        GpsPermissionAction.openAppSettings,
      );
    });

    test('serviceDisabled → openLocationSettings action (device GPS toggle)', () {
      expect(
        resolveGpsPermissionAction(LocationPermissionStatus.serviceDisabled),
        GpsPermissionAction.openLocationSettings,
      );
    });

    test('error → showRetryDialog action', () {
      expect(
        resolveGpsPermissionAction(LocationPermissionStatus.error),
        GpsPermissionAction.showRetryDialog,
      );
    });
  });

  // ---------------------------------------------------------------------------
  // 30m GPS Auto-Completion (Batch 2B)
  // ---------------------------------------------------------------------------

  group('30m GPS Auto-Completion (Batch 2B)', () {
    const baseLat = 12.971600;
    const baseLon = 77.594600;
    const meterDeg = 1.0 / 111320.0;

    test(
        'Valid 30m completion: triggers completion on second qualifying update at >= 30m',
        () {
      int completedCallbacks = 0;
      final detector = SpeedAutoCompletionDetector(
        targetDistanceMeters: 30.0,
        maxAccuracyMeters: 5.0,
        minElapsedSeconds: 2.8,
        requiredConsecutiveUpdates: 2,
        onCompleted: () => completedCallbacks++,
      );

      final now = DateTime.now();

      // Fix 0: start at 0m
      detector.processFix(
        SpeedLocationPoint(
          latitude: baseLat,
          longitude: baseLon,
          accuracy: 3.5,
          timestamp: now,
        ),
        elapsedSeconds: 0.0,
      );
      expect(detector.isCompleted, isFalse);
      expect(detector.consecutiveThresholdUpdates, 0);

      // Fix 1: 10m
      detector.processFix(
        SpeedLocationPoint(
          latitude: baseLat + 10.0 * meterDeg,
          longitude: baseLon,
          accuracy: 3.8,
          timestamp: now.add(const Duration(seconds: 1)),
        ),
        elapsedSeconds: 1.0,
      );
      expect(detector.isCompleted, isFalse);

      // Fix 2: 20m
      detector.processFix(
        SpeedLocationPoint(
          latitude: baseLat + 20.0 * meterDeg,
          longitude: baseLon,
          accuracy: 3.2,
          timestamp: now.add(const Duration(seconds: 2)),
        ),
        elapsedSeconds: 2.0,
      );
      expect(detector.isCompleted, isFalse);

      // Fix 3: 30.5m (1st qualifying update at >= 30m, elapsed 3.1s >= 2.8s)
      final didTrigger1 = detector.processFix(
        SpeedLocationPoint(
          latitude: baseLat + 30.5 * meterDeg,
          longitude: baseLon,
          accuracy: 4.0,
          timestamp: now.add(const Duration(milliseconds: 3100)),
        ),
        elapsedSeconds: 3.1,
      );
      expect(didTrigger1, isFalse);
      expect(detector.consecutiveThresholdUpdates, 1);
      expect(detector.isCompleted, isFalse);
      expect(completedCallbacks, 0);

      // Fix 4: 33.0m (2nd qualifying update at >= 30m, elapsed 3.5s >= 2.8s)
      final didTrigger2 = detector.processFix(
        SpeedLocationPoint(
          latitude: baseLat + 33.0 * meterDeg,
          longitude: baseLon,
          accuracy: 4.2,
          timestamp: now.add(const Duration(milliseconds: 3500)),
        ),
        elapsedSeconds: 3.5,
      );
      expect(didTrigger2, isTrue);
      expect(detector.consecutiveThresholdUpdates, 2);
      expect(detector.isCompleted, isTrue);
      expect(completedCallbacks, 1);
    });

    test('Poor GPS accuracy (> 5.0m) does not trigger auto-completion', () {
      int completedCallbacks = 0;
      final detector = SpeedAutoCompletionDetector(
        targetDistanceMeters: 30.0,
        maxAccuracyMeters: 5.0,
        minElapsedSeconds: 2.8,
        onCompleted: () => completedCallbacks++,
      );

      final now = DateTime.now();

      // All fixes have accuracy 7.0m (> 5.0m)
      for (int i = 0; i < 5; i++) {
        detector.processFix(
          SpeedLocationPoint(
            latitude: baseLat + (i * 10.0 * meterDeg),
            longitude: baseLon,
            accuracy: 7.0, // poor accuracy
            timestamp: now.add(Duration(seconds: i)),
          ),
          elapsedSeconds: i * 1.0,
        );
      }

      expect(detector.isCompleted, isFalse);
      expect(completedCallbacks, 0);
      expect(detector.consecutiveThresholdUpdates, 0);
      expect(detector.cumulativePathDistance, 0.0);
    });

    test('A single qualifying fix at >= 30m does not trigger completion', () {
      int completedCallbacks = 0;
      final detector = SpeedAutoCompletionDetector(
        targetDistanceMeters: 30.0,
        maxAccuracyMeters: 5.0,
        minElapsedSeconds: 2.8,
        requiredConsecutiveUpdates: 2,
        onCompleted: () => completedCallbacks++,
      );

      final now = DateTime.now();

      // Start at 0m
      detector.processFix(
        SpeedLocationPoint(
          latitude: baseLat,
          longitude: baseLon,
          accuracy: 3.0,
          timestamp: now,
        ),
        elapsedSeconds: 0.0,
      );

      // Single jump to 31m at t = 3.2s
      final didTrigger = detector.processFix(
        SpeedLocationPoint(
          latitude: baseLat + 24.0 * meterDeg,
          longitude: baseLon,
          accuracy: 3.0,
          timestamp: now.add(const Duration(milliseconds: 2000)),
        ),
        elapsedSeconds: 2.0,
      );
      expect(didTrigger, isFalse);

      final didTrigger30 = detector.processFix(
        SpeedLocationPoint(
          latitude: baseLat + 31.0 * meterDeg,
          longitude: baseLon,
          accuracy: 3.0,
          timestamp: now.add(const Duration(milliseconds: 3200)),
        ),
        elapsedSeconds: 3.2,
      );

      expect(didTrigger30, isFalse);
      expect(detector.consecutiveThresholdUpdates, 1);
      expect(detector.isCompleted, isFalse);
      expect(completedCallbacks, 0);
    });

    test(
        'Minimum 2.8-second elapsed-time guard prevents premature completion',
        () {
      int completedCallbacks = 0;
      final detector = SpeedAutoCompletionDetector(
        targetDistanceMeters: 30.0,
        maxAccuracyMeters: 5.0,
        minElapsedSeconds: 2.8,
        requiredConsecutiveUpdates: 2,
        onCompleted: () => completedCallbacks++,
      );

      final now = DateTime.now();

      // Runner covers 0m -> 15m -> 30m -> 32m at high speed, but elapsed time is only 2.2s
      detector.processFix(
        SpeedLocationPoint(
          latitude: baseLat,
          longitude: baseLon,
          accuracy: 3.0,
          timestamp: now,
        ),
        elapsedSeconds: 0.0,
      );

      detector.processFix(
        SpeedLocationPoint(
          latitude: baseLat + 15.0 * meterDeg,
          longitude: baseLon,
          accuracy: 3.0,
          timestamp: now.add(const Duration(milliseconds: 1000)),
        ),
        elapsedSeconds: 1.0,
      );

      // Reaches 30m at 2.0s (< 2.8s)
      detector.processFix(
        SpeedLocationPoint(
          latitude: baseLat + 30.5 * meterDeg,
          longitude: baseLon,
          accuracy: 3.0,
          timestamp: now.add(const Duration(milliseconds: 2000)),
        ),
        elapsedSeconds: 2.0,
      );
      expect(detector.isCompleted, isFalse);
      expect(detector.consecutiveThresholdUpdates, 0);

      // Reaches 32m at 2.4s (< 2.8s)
      detector.processFix(
        SpeedLocationPoint(
          latitude: baseLat + 32.0 * meterDeg,
          longitude: baseLon,
          accuracy: 3.0,
          timestamp: now.add(const Duration(milliseconds: 2400)),
        ),
        elapsedSeconds: 2.4,
      );
      expect(detector.isCompleted, isFalse);
      expect(detector.consecutiveThresholdUpdates, 0);
      expect(completedCallbacks, 0);

      // Update at 2.9s (>= 2.8s) -> 1st qualifying
      detector.processFix(
        SpeedLocationPoint(
          latitude: baseLat + 33.0 * meterDeg,
          longitude: baseLon,
          accuracy: 3.0,
          timestamp: now.add(const Duration(milliseconds: 2900)),
        ),
        elapsedSeconds: 2.9,
      );
      expect(detector.consecutiveThresholdUpdates, 1);
      expect(detector.isCompleted, isFalse);

      // Update at 3.2s (>= 2.8s) -> 2nd qualifying -> completes!
      detector.processFix(
        SpeedLocationPoint(
          latitude: baseLat + 34.0 * meterDeg,
          longitude: baseLon,
          accuracy: 3.0,
          timestamp: now.add(const Duration(milliseconds: 3200)),
        ),
        elapsedSeconds: 3.2,
      );
      expect(detector.consecutiveThresholdUpdates, 2);
      expect(detector.isCompleted, isTrue);
      expect(completedCallbacks, 1);
    });

    test(
        'Repeated GPS updates do not trigger duplicate completion callbacks',
        () {
      int completedCallbacks = 0;
      final detector = SpeedAutoCompletionDetector(
        targetDistanceMeters: 30.0,
        maxAccuracyMeters: 5.0,
        minElapsedSeconds: 2.8,
        requiredConsecutiveUpdates: 2,
        onCompleted: () => completedCallbacks++,
      );

      final now = DateTime.now();

      detector.processFix(
        SpeedLocationPoint(
          latitude: baseLat,
          longitude: baseLon,
          accuracy: 3.0,
          timestamp: now,
        ),
        elapsedSeconds: 0.0,
      );

      detector.processFix(
        SpeedLocationPoint(
          latitude: baseLat + 20.0 * meterDeg,
          longitude: baseLon,
          accuracy: 3.0,
          timestamp: now.add(const Duration(seconds: 2)),
        ),
        elapsedSeconds: 2.0,
      );

      detector.processFix(
        SpeedLocationPoint(
          latitude: baseLat + 30.5 * meterDeg,
          longitude: baseLon,
          accuracy: 3.0,
          timestamp: now.add(const Duration(milliseconds: 3000)),
        ),
        elapsedSeconds: 3.0,
      );

      detector.processFix(
        SpeedLocationPoint(
          latitude: baseLat + 33.0 * meterDeg,
          longitude: baseLon,
          accuracy: 3.0,
          timestamp: now.add(const Duration(milliseconds: 3400)),
        ),
        elapsedSeconds: 3.4,
      );

      expect(completedCallbacks, 1);

      // Subsequent GPS updates arriving after completion
      final repeated1 = detector.processFix(
        SpeedLocationPoint(
          latitude: baseLat + 35.0 * meterDeg,
          longitude: baseLon,
          accuracy: 3.0,
          timestamp: now.add(const Duration(milliseconds: 3800)),
        ),
        elapsedSeconds: 3.8,
      );
      final repeated2 = detector.processFix(
        SpeedLocationPoint(
          latitude: baseLat + 40.0 * meterDeg,
          longitude: baseLon,
          accuracy: 3.0,
          timestamp: now.add(const Duration(milliseconds: 4200)),
        ),
        elapsedSeconds: 4.2,
      );

      expect(repeated1, isFalse);
      expect(repeated2, isFalse);
      expect(completedCallbacks, 1);
    });

    test(
        'Manual stop remains functional and cancels future auto-completion triggers',
        () {
      int completedCallbacks = 0;
      final detector = SpeedAutoCompletionDetector(
        targetDistanceMeters: 30.0,
        maxAccuracyMeters: 5.0,
        minElapsedSeconds: 2.8,
        onCompleted: () => completedCallbacks++,
      );

      final now = DateTime.now();

      detector.processFix(
        SpeedLocationPoint(
          latitude: baseLat,
          longitude: baseLon,
          accuracy: 3.0,
          timestamp: now,
        ),
        elapsedSeconds: 0.0,
      );

      detector.processFix(
        SpeedLocationPoint(
          latitude: baseLat + 15.0 * meterDeg,
          longitude: baseLon,
          accuracy: 3.0,
          timestamp: now.add(const Duration(seconds: 2)),
        ),
        elapsedSeconds: 2.0,
      );

      // Athlete decides to stop manually before reaching 30m
      detector.markCompleted();
      expect(detector.isCompleted, isTrue);

      // Late GPS fix arrives at 35m
      final triggered = detector.processFix(
        SpeedLocationPoint(
          latitude: baseLat + 35.0 * meterDeg,
          longitude: baseLon,
          accuracy: 3.0,
          timestamp: now.add(const Duration(seconds: 4)),
        ),
        elapsedSeconds: 4.0,
      );

      expect(triggered, isFalse);
      expect(completedCallbacks, 0);
    });

    test(
        'SpeedLocationService live lifecycle auto-completes at 30m with injected position stream',
        () async {
      final positionController = StreamController<Position>();
      int autoCompletionFired = 0;

      final service = SpeedLocationService(
        customPositionStream: positionController.stream,
      );

      double mockElapsed = 0.0;
      await service.startCollection(
        enableAutoCompletion30m: true,
        onAutoCompleted: () => autoCompletionFired++,
        elapsedSecondsProvider: () => mockElapsed,
      );

      expect(service.isCollecting, isTrue);
      expect(service.autoCompletionDetector, isNotNull);

      final now = DateTime.now();

      // Fix 0: 0m
      mockElapsed = 0.0;
      positionController.add(Position(
        latitude: baseLat,
        longitude: baseLon,
        timestamp: now,
        accuracy: 3.0,
        altitude: 900.0,
        altitudeAccuracy: 1.0,
        heading: 0.0,
        headingAccuracy: 1.0,
        speed: 0.0,
        speedAccuracy: 0.5,
      ));
      await Future<void>.delayed(const Duration(milliseconds: 25));

      // Fix 1: 15m
      mockElapsed = 1.5;
      positionController.add(Position(
        latitude: baseLat + 15.0 * meterDeg,
        longitude: baseLon,
        timestamp: now.add(const Duration(milliseconds: 1500)),
        accuracy: 3.0,
        altitude: 900.0,
        altitudeAccuracy: 1.0,
        heading: 0.0,
        headingAccuracy: 1.0,
        speed: 8.0,
        speedAccuracy: 0.5,
      ));
      await Future<void>.delayed(const Duration(milliseconds: 25));

      // Fix 2: 30.5m (1st qualifying update at >=30m, elapsed 3.0s >= 2.8s)
      mockElapsed = 3.0;
      positionController.add(Position(
        latitude: baseLat + 30.5 * meterDeg,
        longitude: baseLon,
        timestamp: now.add(const Duration(milliseconds: 3000)),
        accuracy: 3.0,
        altitude: 900.0,
        altitudeAccuracy: 1.0,
        heading: 0.0,
        headingAccuracy: 1.0,
        speed: 8.5,
        speedAccuracy: 0.5,
      ));
      await Future<void>.delayed(const Duration(milliseconds: 25));
      expect(autoCompletionFired, 0);

      // Fix 3: 33.0m (2nd qualifying update at >=30m -> triggers completion!)
      mockElapsed = 3.4;
      positionController.add(Position(
        latitude: baseLat + 33.0 * meterDeg,
        longitude: baseLon,
        timestamp: now.add(const Duration(milliseconds: 3400)),
        accuracy: 3.0,
        altitude: 900.0,
        altitudeAccuracy: 1.0,
        heading: 0.0,
        headingAccuracy: 1.0,
        speed: 8.0,
        speedAccuracy: 0.5,
      ));
      await Future<void>.delayed(const Duration(milliseconds: 30));

      expect(autoCompletionFired, 1);

      // Stop collection and verify summary
      final summary = service.stopCollection(durationSeconds: 3.4);
      expect(summary.dataQuality, SpeedLocationDataQuality.plausibleTrajectory);
      expect(summary.hasUsableGpsData, isTrue);

      service.dispose();
      await positionController.close();
    });

    test(
        'GPS stream failure preserves manual completion without auto-completing',
        () async {
      final positionController = StreamController<Position>();
      int autoCompletionFired = 0;

      final service = SpeedLocationService(
        customPositionStream: positionController.stream,
      );

      await service.startCollection(
        enableAutoCompletion30m: true,
        onAutoCompleted: () => autoCompletionFired++,
      );

      // Inject error into stream
      positionController.addError(Exception('Location hardware failure'));
      await Future<void>.delayed(const Duration(milliseconds: 25));

      expect(service.hasEncounteredError, isTrue);
      expect(autoCompletionFired, 0);

      // Manual stop produces fallback summary gracefully
      final summary = service.stopCollection(durationSeconds: 4.5);
      expect(summary.dataQuality, SpeedLocationDataQuality.unavailable);
      expect(summary.hasUsableGpsData, isFalse);
      expect(summary.timingMethod, 'runner_self_timed_30m');

      service.dispose();
      await positionController.close();
    });
  });
}
