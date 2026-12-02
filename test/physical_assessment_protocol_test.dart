import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:athlete_iq/core/utils/scoring_engine.dart';
import 'package:athlete_iq/models/assessment_result.dart';
import 'package:athlete_iq/features/assessment/assessment_result_screen.dart';
import 'package:athlete_iq/features/assessment/live_assessment_screen.dart';

void main() {
  group('ScoringEngine Provisional Sanity Validation', () {
    test('Speed: rejects physically impossible or interrupted sprint times', () {
      // Physically unfeasible fast sprint (< 2.80s)
      final tooFast = ScoringEngine.validateRawMetric('Speed', 2.10);
      expect(tooFast.isValid, isFalse);
      expect(tooFast.errorMessage, contains('physically unfeasible for a 30m sprint'));

      // Zero or negative
      expect(ScoringEngine.validateRawMetric('Speed', 0.0).isValid, isFalse);
      expect(ScoringEngine.validateRawMetric('Speed', -1.5).isValid, isFalse);

      // Walked or interrupted sprint (> 15.00s)
      final tooSlow = ScoringEngine.validateRawMetric('Speed', 16.50);
      expect(tooSlow.isValid, isFalse);
      expect(tooSlow.errorMessage, contains('exceeds 15.00 s'));

      // Valid sprint times
      expect(ScoringEngine.validateRawMetric('Speed', 3.65).isValid, isTrue);
      expect(ScoringEngine.validateRawMetric('Speed', 4.50).isValid, isTrue);
      expect(ScoringEngine.validateRawMetric('Speed', 6.20).isValid, isTrue);
    });

    test('Agility: rejects cut-course or interrupted shuttle times', () {
      // Premature or cut course (< 3.50s)
      final tooFast = ScoringEngine.validateRawMetric('Agility', 2.80);
      expect(tooFast.isValid, isFalse);
      expect(tooFast.errorMessage, contains('physically unfeasible for a 5-10-5 shuttle'));

      // Interrupted shuttle (> 16.00s)
      final tooSlow = ScoringEngine.validateRawMetric('Agility', 18.00);
      expect(tooSlow.isValid, isFalse);
      expect(tooSlow.errorMessage, contains('exceeds 16.00 s'));

      // Valid agility times
      expect(ScoringEngine.validateRawMetric('Agility', 4.25).isValid, isTrue);
      expect(ScoringEngine.validateRawMetric('Agility', 5.60).isValid, isTrue);
    });

    test('Endurance: rejects incomplete plank holds (<15s) and implausible durations', () {
      // Incomplete trial (< 15s)
      final incomplete = ScoringEngine.validateRawMetric('Endurance', 12.0);
      expect(incomplete.isValid, isFalse);
      expect(incomplete.errorMessage, contains('Plank hold was under 15 seconds'));

      // Upper limit exceeded (> 600s)
      final tooLong = ScoringEngine.validateRawMetric('Endurance', 700.0);
      expect(tooLong.isValid, isFalse);

      // Valid plank hold
      expect(ScoringEngine.validateRawMetric('Endurance', 45.0).isValid, isTrue);
      expect(ScoringEngine.validateRawMetric('Endurance', 180.0).isValid, isTrue);
    });

    test('Balance: rejects immediate failure (<3s) and implausible holds', () {
      // Immediate foot touch / loss of balance (< 3s)
      final incomplete = ScoringEngine.validateRawMetric('Balance', 2.1);
      expect(incomplete.isValid, isFalse);
      expect(incomplete.errorMessage, contains('Balance hold was under 3 seconds'));

      // Upper limit exceeded (> 180s)
      final tooLong = ScoringEngine.validateRawMetric('Balance', 240.0);
      expect(tooLong.isValid, isFalse);

      // Valid balance hold
      expect(ScoringEngine.validateRawMetric('Balance', 25.0).isValid, isTrue);
      expect(ScoringEngine.validateRawMetric('Balance', 60.0).isValid, isTrue);
    });

    test('Reaction: rejects anticipatory false-start latency and severe timeouts', () {
      // Physiological anticipatory tap (< 120ms)
      final anticipatory = ScoringEngine.validateRawMetric('Reaction', 85.0);
      expect(anticipatory.isValid, isFalse);
      expect(anticipatory.errorMessage, contains('anticipatory'));

      // Timeout (> 3000ms)
      final timeout = ScoringEngine.validateRawMetric('Reaction', 3200.0);
      expect(timeout.isValid, isFalse);
      expect(timeout.errorMessage, contains('exceeds 3000 ms'));

      // Valid reaction latency
      expect(ScoringEngine.validateRawMetric('Reaction', 220.0).isValid, isTrue);
    });
  });

  group('AssessmentResult Model Protocol Metadata Serialization', () {
    test('serializes and deserializes timingMethod and protocolNotes', () {
      final result = AssessmentResult(
        id: 'speed-test-v2',
        userId: 'athlete-101',
        type: 'Speed',
        rawMetric: 4.12,
        metricUnit: 'seconds',
        normalizedScore: 89.0,
        performanceRating: 'Excellent',
        strengthHighlight: 'Recorded 30m sprint effort',
        focusArea: 'Sprint drive phase',
        timestamp: DateTime(2026, 10, 27, 18, 0),
        timingMethod: 'coach_stopwatch_30m',
        protocolNotes: '30m Sprint Protocol (Timer-Assisted)',
      );

      final map = result.toMap();
      expect(map['timingMethod'], 'coach_stopwatch_30m');
      expect(map['protocolNotes'], '30m Sprint Protocol (Timer-Assisted)');

      final restored = AssessmentResult.fromMap(map, 'speed-test-v2');
      expect(restored.timingMethod, 'coach_stopwatch_30m');
      expect(restored.protocolNotes, '30m Sprint Protocol (Timer-Assisted)');
      expect(restored.rawMetric, 4.12);
    });

    test('safely parses historical records without timingMethod as unverified', () {
      final legacyRecord = {
        'userId': 'athlete-legacy',
        'type': 'Speed',
        'rawMetric': 4.50,
        'metricUnit': 'seconds',
        'normalizedScore': 80.0,
        'performanceRating': 'Good',
        'strengthHighlight': 'Sprint effort',
        'focusArea': 'Form',
      };

      final restored = AssessmentResult.fromMap(legacyRecord, 'legacy-speed-1');
      expect(restored.timingMethod, isNull);
      expect(restored.protocolNotes, isNull);
    });
  });

  group('AssessmentResultScreen Protocol Transparency UI', () {
    testWidgets('renders verified protocol card when timingMethod is present', (tester) async {
      final result = AssessmentResult(
        id: 'speed-result-verified',
        userId: 'athlete-202',
        type: 'Speed',
        rawMetric: 4.05,
        metricUnit: 'seconds',
        normalizedScore: 91.0,
        performanceRating: 'Elite Performance',
        strengthHighlight: 'Explosive start',
        focusArea: 'Finish lean',
        timestamp: DateTime(2026, 10, 27, 18, 30),
        timingMethod: 'coach_stopwatch_30m',
        protocolNotes: '30m Sprint Protocol (Timer-Assisted)',
      );

      await tester.pumpWidget(
        MaterialApp(
          home: AssessmentResultScreen(result: result),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('30m Sprint Protocol (Timer-Assisted)'), findsOneWidget);
      expect(find.textContaining('coach_stopwatch_30m'), findsOneWidget);
      expect(find.byIcon(Icons.verified_outlined), findsOneWidget);
    });

    testWidgets('renders Legacy/Unverified Timing badge when timingMethod is null', (tester) async {
      final legacyResult = AssessmentResult(
        id: 'legacy-endurance',
        userId: 'athlete-303',
        type: 'Endurance',
        rawMetric: 120.0,
        metricUnit: 'seconds',
        normalizedScore: 68.0,
        performanceRating: 'Good',
        strengthHighlight: 'Sustained hold',
        focusArea: 'Pacing',
        timestamp: DateTime(2026, 9, 1, 10, 0),
        timingMethod: null,
        protocolNotes: null,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: AssessmentResultScreen(result: legacyResult),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Legacy / Unverified Timing'), findsOneWidget);
      expect(find.textContaining('Recorded prior to protocol standardization'), findsOneWidget);
      expect(find.byIcon(Icons.history_rounded), findsOneWidget);
    });
  });

  group('LiveAssessmentScreen Protocol UI Elements', () {
    testWidgets('Agility test displays 3-cone layout and advances through stages', (tester) async {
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

      // Verify countdown is active initially
      expect(find.text('GET READY!'), findsOneWidget);

      // Advance through countdown (3 seconds)
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();

      // Countdown finished, live agility view is visible
      expect(find.text('Cone 2 (Left)'), findsOneWidget);
      expect(find.text('Cone 1 (Center)'), findsOneWidget);
      expect(find.text('Cone 3 (Right)'), findsOneWidget);
      expect(find.text('Step 1/3: Sprint 5 yds Right to touch Cone 3'), findsOneWidget);

      // Tap Cone 3 checkpoint
      await tester.tap(find.text('CONE 3 TOUCHED (RIGHT)'));
      await tester.pumpAndSettle();

      expect(find.text('Step 2/3: Cut & sprint 10 yds Left to touch Cone 2'), findsOneWidget);

      // Tap Cone 2 checkpoint
      await tester.tap(find.text('CONE 2 TOUCHED (LEFT)'));
      await tester.pumpAndSettle();

      expect(find.text('Step 3/3: Cut & sprint 5 yds through Center Finish'), findsOneWidget);
      expect(find.text('FINISH SHUTTLE (CENTER LINE)'), findsOneWidget);
    });

    testWidgets('Endurance displays prominent Form Broke / Loss of Posture stop button', (tester) async {
      final testData = {
        'type': 'Endurance',
        'title': '❤️ Forearm Plank Hold',
        'icon': Icons.favorite_rounded,
        'color': Colors.red,
        'metricUnit': 'seconds',
        'duration': '2 - 5 mins',
      };

      await tester.pumpWidget(
        MaterialApp(
          home: LiveAssessmentScreen(testData: testData),
        ),
      );

      // Advance through countdown
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();

      expect(find.text('FORM BROKE / LOSS OF POSTURE (STOP)'), findsOneWidget);
      expect(find.textContaining('Hold straight spine from head to heels'), findsOneWidget);
    });

    testWidgets('Balance displays Loss of Balance stop button and stance reminder', (tester) async {
      final testData = {
        'type': 'Balance',
        'title': '⚖️ Single-Leg Stance Test',
        'icon': Icons.balance_rounded,
        'color': Colors.indigo,
        'metricUnit': 'seconds',
        'duration': '1 - 3 mins',
        'balanceLeg': 'dominant',
      };

      await tester.pumpWidget(
        MaterialApp(
          home: LiveAssessmentScreen(testData: testData),
        ),
      );

      // Advance through countdown
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();

      expect(find.text('LOSS OF BALANCE / FOOT TOUCH (STOP)'), findsOneWidget);
      expect(find.textContaining('Dominant Leg'), findsOneWidget);
    });

    testWidgets('F3: Tapping close button during active test shows exit confirmation dialog', (tester) async {
      final testData = {
        'type': 'Speed',
        'title': '⚡ 30m Sprint Test',
        'icon': Icons.bolt_rounded,
        'color': Colors.amber,
        'metricUnit': 's',
        'duration': '1 - 2 mins',
      };

      await tester.pumpWidget(
        MaterialApp(
          home: LiveAssessmentScreen(testData: testData),
        ),
      );

      // Advance through countdown to active running state
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();

      expect(find.text('Speed TEST IN PROGRESS'), findsOneWidget);

      // Verify the close button is present and tap it during active test
      final closeButton = find.byIcon(Icons.close_rounded);
      expect(closeButton, findsOneWidget);
      await tester.tap(closeButton);
      await tester.pumpAndSettle();

      // Exit confirmation dialog appears
      expect(find.text('Exit Speed Test?'), findsOneWidget);
      expect(find.textContaining('Your active Speed assessment is currently in progress'), findsOneWidget);
      expect(find.text('CANCEL / RESUME'), findsOneWidget);
      expect(find.text('DISCARD & EXIT'), findsOneWidget);

      // Tap CANCEL / RESUME
      await tester.tap(find.text('CANCEL / RESUME'));
      await tester.pumpAndSettle();

      // Dialog is dismissed and assessment is still active on screen
      expect(find.text('Exit Speed Test?'), findsNothing);
      expect(find.text('Speed TEST IN PROGRESS'), findsOneWidget);
    });

    testWidgets('F3: Confirming exit dismisses dialog and navigates back', (tester) async {
      final testData = {
        'type': 'Speed',
        'title': '⚡ 30m Sprint Test',
        'icon': Icons.bolt_rounded,
        'color': Colors.amber,
        'metricUnit': 's',
        'duration': '1 - 2 mins',
      };

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () {
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => LiveAssessmentScreen(testData: testData),
                    ),
                  );
                },
                child: const Text('LAUNCH'),
              ),
            ),
          ),
        ),
      );

      // Launch screen
      await tester.tap(find.text('LAUNCH'));
      await tester.pumpAndSettle();

      // Advance through countdown
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();

      expect(find.text('Speed TEST IN PROGRESS'), findsOneWidget);

      // Tap close button during active test
      await tester.tap(find.byIcon(Icons.close_rounded));
      await tester.pumpAndSettle();

      expect(find.text('Exit Speed Test?'), findsOneWidget);

      // Tap DISCARD & EXIT
      await tester.tap(find.text('DISCARD & EXIT'));
      await tester.pumpAndSettle();

      // Navigated back to previous screen
      expect(find.text('Exit Speed Test?'), findsNothing);
      expect(find.text('Speed TEST IN PROGRESS'), findsNothing);
      expect(find.text('LAUNCH'), findsOneWidget);
    });
  });
}
