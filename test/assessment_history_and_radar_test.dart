import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:athlete_iq/core/services/auth_service.dart';
import 'package:athlete_iq/models/assessment_result.dart';
import 'package:athlete_iq/shared/widgets/radar_chart_widget.dart';
import 'package:athlete_iq/features/progress/progress_tracking_screen.dart';
import 'package:athlete_iq/features/progress/widgets/assessment_comparison_widget.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });
  group('Attribute Radar Chart & Incomplete Profile Handling', () {
    testWidgets('Empty / unassessed profile displays pending profile state without fake scores', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: RadarChartWidget(
                attributeScores: {},
              ),
            ),
          ),
        ),
      );

      expect(find.text('Athletic Pentagon Profile'), findsOneWidget);
      expect(find.text('0 of 5 Physical Attributes Assessed'), findsOneWidget);
      expect(find.text('0 / 5'), findsOneWidget);
      expect(find.textContaining('Complete at least 3 physical tests to render the full'), findsOneWidget);

      // In accessible breakdown, unassessed attributes are marked Pending
      expect(find.text('Not yet assessed • 30m Sprint Protocol'), findsOneWidget);
      expect(find.text('Not yet assessed • 5-10-5 Shuttle Protocol'), findsOneWidget);
      expect(find.text('Not yet assessed • Visual Stimulus Latency'), findsOneWidget);
      expect(find.text('Not yet assessed • Forearm Plank / Cooper Run'), findsOneWidget);
      expect(find.text('Not yet assessed • Single-Leg Stance Balance'), findsOneWidget);
    });

    testWidgets('Partial profile (2 of 5 attributes) represents pending attributes honestly', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: RadarChartWidget(
                attributeScores: {
                  'Speed': 85.0,
                  'Agility': 72.0,
                },
                attributeProtocols: {
                  'Speed': '30m Sprint (Coach-Timed)',
                  'Agility': '5-10-5 Shuttle (Sensor)',
                },
              ),
            ),
          ),
        ),
      );

      expect(find.text('2 of 5 Physical Attributes Assessed'), findsOneWidget);
      expect(find.text('2 / 5'), findsOneWidget);

      // Assessed attributes have exact scores and ratings
      expect(find.text('85'), findsOneWidget);
      expect(find.text('72'), findsOneWidget);
      expect(find.textContaining('Excellent • 30m Sprint (Coach-Timed)'), findsOneWidget);
      expect(find.textContaining('Good • 5-10-5 Shuttle (Sensor)'), findsOneWidget);

      // Unassessed attributes are marked Pending
      expect(find.text('Not yet assessed • Visual Stimulus Latency'), findsOneWidget);
    });

    testWidgets('Full profile (5 attributes) renders radar polygon and scale disclosure', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: RadarChartWidget(
                attributeScores: {
                  'Speed': 88.0,
                  'Agility': 80.0,
                  'Reaction': 75.0,
                  'Endurance': 68.0,
                  'Balance': 92.0,
                },
                attributeProtocols: {
                  'Endurance': '12-Min Cooper Run (Aerobic)',
                },
              ),
            ),
          ),
        ),
      );

      // Renders score labels
      expect(find.text('ATTRIBUTE READINESS BREAKDOWN'), findsOneWidget);
      expect(find.text('88'), findsOneWidget);
      expect(find.text('80'), findsOneWidget);
      expect(find.text('75'), findsOneWidget);
      expect(find.text('68'), findsOneWidget);
      expect(find.text('92'), findsOneWidget);

      // Protocol badge on Endurance
      expect(find.text('12-Min Cooper Run (Aerobic)'), findsWidgets);

      // Transparent scoring scale and endurance limitation notice
      expect(find.textContaining('Scoring Scale: All physical attributes are normalized'), findsOneWidget);
      expect(find.textContaining('Forearm Plank (core isometric endurance) and 12-Minute Cooper Run (aerobic cardiovascular capacity) test distinct physiological systems'), findsOneWidget);
    });
  });

  group('Endurance Protocol Comparability & Assessment Comparisons', () {
    testWidgets('Prevents misleading diff between Plank (seconds) and Cooper Run (meters)', (tester) async {
      final now = DateTime.now();

      final history = [
        // Test 1: Forearm Plank Hold (seconds)
        AssessmentResult(
          id: 'endurance-plank-1',
          userId: 'athlete-test',
          type: 'Endurance',
          rawMetric: 60.0,
          metricUnit: 'seconds',
          normalizedScore: 40.0,
          performanceRating: 'Average',
          strengthHighlight: 'Core stability',
          focusArea: 'Hip posture',
          timestamp: now.subtract(const Duration(days: 7)),
          enduranceProtocol: 'plank',
          timingMethod: 'timer_assisted_manual_plank',
        ),
        // Test 2: 12-Min Cooper Run (meters)
        AssessmentResult(
          id: 'endurance-cooper-1',
          userId: 'athlete-test',
          type: 'Endurance',
          rawMetric: 2400.0,
          metricUnit: 'm',
          normalizedScore: 67.0,
          performanceRating: 'Good',
          strengthHighlight: 'Aerobic pacing',
          focusArea: 'Speed endurance',
          timestamp: now,
          enduranceProtocol: 'cooper',
          timingMethod: 'gps_assisted_cooper_12min',
          enduranceDistanceMeters: 2400.0,
        ),
      ];

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: AssessmentComparisonWidget(history: history),
            ),
          ),
        ),
      );

      // Should display notice that earlier test used a different protocol
      expect(find.textContaining('Previous test used a different endurance protocol (Plank Hold)'), findsOneWidget);
      expect(find.textContaining('Like-for-like comparison requires two assessments of the same protocol'), findsOneWidget);

      // Should not claim improvement across different protocols
      expect(find.textContaining('+27 pts'), findsNothing);
    });

    testWidgets('Correctly compares like-for-like Cooper Run assessments in meters', (tester) async {
      final now = DateTime.now();

      final history = [
        AssessmentResult(
          id: 'cooper-1',
          userId: 'athlete-test',
          type: 'Endurance',
          rawMetric: 2000.0,
          metricUnit: 'm',
          normalizedScore: 50.0,
          performanceRating: 'Average',
          strengthHighlight: 'Aerobic base',
          focusArea: 'Pacing',
          timestamp: now.subtract(const Duration(days: 14)),
          enduranceProtocol: 'cooper',
          timingMethod: 'gps_assisted_cooper_12min',
        ),
        AssessmentResult(
          id: 'cooper-2',
          userId: 'athlete-test',
          type: 'Endurance',
          rawMetric: 2400.0,
          metricUnit: 'm',
          normalizedScore: 67.0,
          performanceRating: 'Good',
          strengthHighlight: 'Aerobic base',
          focusArea: 'Pacing',
          timestamp: now,
          enduranceProtocol: 'cooper',
          timingMethod: 'gps_assisted_cooper_12min',
        ),
      ];

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: AssessmentComparisonWidget(history: history),
            ),
          ),
        ),
      );

      // Should compute like-for-like improvement (+17 pts)
      expect(find.textContaining('+17 pts'), findsOneWidget);
      expect(find.text('12-Min Cooper Run (Aerobic)'), findsOneWidget);
      expect(find.text('(2000.0 m)'), findsOneWidget);
      expect(find.text('(2400.0 m)'), findsOneWidget);
    });

    testWidgets('Correctly compares like-for-like Forearm Plank assessments in seconds', (tester) async {
      final now = DateTime.now();

      final history = [
        AssessmentResult(
          id: 'plank-1',
          userId: 'athlete-test',
          type: 'Endurance',
          rawMetric: 45.0,
          metricUnit: 'seconds',
          normalizedScore: 35.0,
          performanceRating: 'Developing',
          strengthHighlight: 'Initial hold',
          focusArea: 'Hip posture',
          timestamp: now.subtract(const Duration(days: 10)),
          enduranceProtocol: 'plank',
          timingMethod: 'timer_assisted_manual_plank',
        ),
        AssessmentResult(
          id: 'plank-2',
          userId: 'athlete-test',
          type: 'Endurance',
          rawMetric: 90.0,
          metricUnit: 'seconds',
          normalizedScore: 50.0,
          performanceRating: 'Average',
          strengthHighlight: 'Core engagement',
          focusArea: 'Breathing',
          timestamp: now,
          enduranceProtocol: 'plank',
          timingMethod: 'timer_assisted_manual_plank',
        ),
      ];

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: AssessmentComparisonWidget(history: history),
            ),
          ),
        ),
      );

      expect(find.textContaining('+15 pts'), findsOneWidget);
      expect(find.text('Forearm Plank Hold (Core)'), findsOneWidget);
      expect(find.text('(45.0 seconds)'), findsOneWidget);
      expect(find.text('(90.0 seconds)'), findsOneWidget);
    });
  });

  group('ProgressTrackingScreen History, Empty States & Filtering', () {
    testWidgets('Renders empty history state with call to action', (tester) async {
      final mockAuth = AuthService();
      mockAuth.markInitialAuthResolvedForTesting();

      await tester.pumpWidget(
        ChangeNotifierProvider<AuthService>.value(
          value: mockAuth,
          child: const MaterialApp(
            home: ProgressTrackingScreen(),
          ),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.text('No Historical Assessments Yet'), findsOneWidget);
      expect(find.text('START FIRST ASSESSMENT'), findsOneWidget);
    });

    testWidgets('Demo Mode provides isolated demo history with protocol badges', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final demoAuth = AuthService();
      demoAuth.enableExplicitDemoMode();

      await tester.pumpWidget(
        ChangeNotifierProvider<AuthService>.value(
          value: demoAuth,
          child: const MaterialApp(
            home: ProgressTrackingScreen(),
          ),
        ),
      );

      await tester.pumpAndSettle();

      // Demonstrates history presence
      expect(find.text('Assessment History Log'), findsOneWidget);
      expect(find.text('Filter Assessment Logs'), findsOneWidget);

      // Switch to Radar Tab
      await tester.tap(find.text('Attribute Radar'));
      await tester.pumpAndSettle();

      expect(find.text('ATTRIBUTE READINESS BREAKDOWN'), findsOneWidget);
      expect(find.textContaining('Scoring Scale: All physical attributes are normalized'), findsOneWidget);
    });

    testWidgets('Filters assessment history by category cleanly', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final demoAuth = AuthService();
      demoAuth.enableExplicitDemoMode();

      await tester.pumpWidget(
        ChangeNotifierProvider<AuthService>.value(
          value: demoAuth,
          child: const MaterialApp(
            home: ProgressTrackingScreen(),
          ),
        ),
      );

      await tester.pumpAndSettle();

      // Tap on Speed filter chip using unique key
      await tester.tap(find.byKey(const ValueKey('history_filter_chip_Speed')));
      await tester.pumpAndSettle();

      expect(find.text('Speed Assessment'), findsWidgets);
    });
  });
}
