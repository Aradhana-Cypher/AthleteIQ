import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:athlete_iq/core/services/auth_service.dart';
import 'package:athlete_iq/core/services/ai_coach_service.dart';
import 'package:athlete_iq/core/services/firestore_service.dart';
import 'package:athlete_iq/features/progress/widgets/assessment_comparison_widget.dart';
import 'package:athlete_iq/features/progress/widgets/progress_line_chart.dart';
import 'package:athlete_iq/features/progress/progress_tracking_screen.dart';
import 'package:athlete_iq/models/assessment_result.dart';
import 'package:athlete_iq/models/athlete_profile.dart';

void main() {
  group('Canonical Downstream Eligibility Unit Tests', () {
    test('1. Incomplete Reaction is excluded from official analytics', () {
      final incompleteReaction = AssessmentResult(
        id: 'reaction-inc-1',
        userId: 'u1',
        type: 'Reaction',
        rawMetric: 0.0,
        metricUnit: 'ms',
        normalizedScore: 0.0,
        performanceRating: 'Incomplete',
        strengthHighlight: 'Incomplete',
        focusArea: 'Latency',
        timestamp: DateTime.now(),
        timingMethod: 'touchscreen_visual_stimulus',
        timeoutCount: 5,
        trialLatenciesMs: [210, 220, 230], // only 3 partial trials
      );

      expect(incompleteReaction.isIncomplete, isTrue);
      expect(incompleteReaction.isCompleted, isFalse);
      expect(incompleteReaction.isEligibleForOfficialAnalytics, isFalse);
    });

    test('2. Verified completed Reaction remains eligible', () {
      final verifiedReaction = AssessmentResult(
        id: 'reaction-ver-1',
        userId: 'u1',
        type: 'Reaction',
        rawMetric: 215.0,
        metricUnit: 'ms',
        normalizedScore: 85.0,
        performanceRating: 'Excellent',
        strengthHighlight: 'Repeatable reflexes',
        focusArea: 'Consistency',
        timestamp: DateTime.now(),
        timingMethod: 'touchscreen_visual_stimulus',
        timeoutCount: 1,
        trialLatenciesMs: [
          190,
          205,
          210,
          220,
          195,
          200,
          230,
          215,
          225,
          210,
        ], // 10 valid trials
      );

      expect(verifiedReaction.isIncomplete, isFalse);
      expect(verifiedReaction.isCompleted, isTrue);
      expect(verifiedReaction.isEligibleForOfficialAnalytics, isTrue);
    });

    test('3. Unverified Solo assessment is excluded from official analytics', () {
      final soloSpeed = AssessmentResult(
        id: 'speed-solo-1',
        userId: 'u1',
        type: 'Speed',
        rawMetric: 4.10,
        metricUnit: 'seconds',
        normalizedScore: 88.0,
        performanceRating: 'Excellent',
        strengthHighlight: 'Sprint',
        focusArea: 'Finish',
        timestamp: DateTime.now(),
        timingMethod: 'runner_self_timed_30m',
        protocolNotes: '30m Sprint Protocol (Solo Runner)',
      );

      final soloAgility = AssessmentResult(
        id: 'agility-solo-1',
        userId: 'u1',
        type: 'Agility',
        rawMetric: 4.80,
        metricUnit: 'seconds',
        normalizedScore: 85.0,
        performanceRating: 'Good',
        strengthHighlight: 'Cuts',
        focusArea: 'Balance',
        timestamp: DateTime.now(),
        timingMethod: 'unverifiedSoloPractice',
      );

      expect(soloSpeed.isEligibleForOfficialAnalytics, isFalse);
      expect(soloAgility.isEligibleForOfficialAnalytics, isFalse);
    });

    test('4. Unverified Manual assessment is excluded from official analytics', () {
      final manualAgility = AssessmentResult(
        id: 'agility-manual-1',
        userId: 'u1',
        type: 'Agility',
        rawMetric: 4.90,
        metricUnit: 'seconds',
        normalizedScore: 82.0,
        performanceRating: 'Good',
        strengthHighlight: 'Cuts',
        focusArea: 'Plant',
        timestamp: DateTime.now(),
        timingMethod: 'unverifiedManualTiming',
      );

      expect(manualAgility.isEligibleForOfficialAnalytics, isFalse);
    });

    test('5. Legacy-unknown assessment is excluded from official analytics', () {
      final legacy = AssessmentResult(
        id: 'legacy-1',
        userId: 'u1',
        type: 'Speed',
        rawMetric: 4.25,
        metricUnit: 'seconds',
        normalizedScore: 80.0,
        performanceRating: 'Good',
        strengthHighlight: 'Sprint',
        focusArea: 'Start',
        timestamp: DateTime.now(),
        // timingMethod omitted -> null
      );

      expect(legacy.isLegacyUnknown, isTrue);
      expect(legacy.isEligibleForOfficialAnalytics, isFalse);
    });

    test('13. Historical serialization remains backward-compatible', () {
      final map = {
        'id': 'legacy-map-1',
        'userId': 'user-101',
        'type': 'Reaction',
        'rawMetric': 240.0,
        'metricUnit': 'ms',
        'normalizedScore': 75.0,
        'performanceRating': 'Good',
        'strengthHighlight': 'Steady',
        'focusArea': 'Anticipation',
        'timestamp': DateTime(2026, 1, 1).toIso8601String(),
        // No timingMethod or timeoutCount in historical data
      };

      final restored = AssessmentResult.fromMap(map, 'legacy-map-1');
      expect(restored.timingMethod, isNull);
      expect(restored.timeoutCount, isNull);
      expect(restored.isLegacyUnknown, isTrue);
      expect(restored.isEligibleForOfficialAnalytics, isFalse);
    });
  });

  group('Downstream Consumer Widget & Data Protection Tests', () {
    testWidgets(
      '6. Comparison does not report false decline from an incomplete attempt',
      (tester) async {
        final now = DateTime.now();
        final history = [
          AssessmentResult(
            id: 'reaction-comp-1',
            userId: 'u1',
            type: 'Reaction',
            rawMetric: 215.0,
            metricUnit: 'ms',
            normalizedScore: 85.0,
            performanceRating: 'Excellent',
            strengthHighlight: 'Reflexes',
            focusArea: 'Consistency',
            timestamp: now.subtract(const Duration(days: 2)),
            timingMethod: 'touchscreen_visual_stimulus',
            trialLatenciesMs: List.filled(10, 215),
          ),
          // Incomplete attempt done today with score 0.0
          AssessmentResult(
            id: 'reaction-inc-2',
            userId: 'u1',
            type: 'Reaction',
            rawMetric: 0.0,
            metricUnit: 'ms',
            normalizedScore: 0.0,
            performanceRating: 'Incomplete',
            strengthHighlight: 'Incomplete',
            focusArea: 'Latency',
            timestamp: now,
            timingMethod: 'touchscreen_visual_stimulus',
            timeoutCount: 5,
            trialLatenciesMs: [210, 220],
          ),
        ];

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(body: AssessmentComparisonWidget(history: history)),
          ),
        );
        await tester.pumpAndSettle();

        // Incomplete attempt is ignored. With only 1 eligible result, it should render single assessment baseline state
        expect(find.textContaining('-85 pts'), findsNothing);
        expect(find.textContaining('DECLINE'), findsNothing);
        expect(
          find.textContaining('1 Assessment Recorded (Baseline)'),
          findsOneWidget,
        );
      },
    );

    testWidgets('7. Progress trend excludes ineligible records', (tester) async {
      final now = DateTime.now();
      final history = [
        AssessmentResult(
          id: 'speed-1',
          userId: 'u1',
          type: 'Speed',
          rawMetric: 4.10,
          metricUnit: 'seconds',
          normalizedScore: 88.0,
          performanceRating: 'Excellent',
          strengthHighlight: 'Speed',
          focusArea: 'Drive',
          timestamp: now.subtract(const Duration(days: 2)),
          timingMethod: 'coach_stopwatch_30m',
        ),
        AssessmentResult(
          id: 'speed-solo',
          userId: 'u1',
          type: 'Speed',
          rawMetric: 4.05,
          metricUnit: 'seconds',
          normalizedScore: 90.0,
          performanceRating: 'Elite',
          strengthHighlight: 'Speed',
          focusArea: 'Drive',
          timestamp: now,
          timingMethod: 'runner_self_timed_30m', // Solo practice - ineligible
        ),
      ];

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: ProgressLineChartWidget(history: history)),
        ),
      );
      await tester.pumpAndSettle();

      // Should only contain the single verified coach-timed baseline (88 pts)
      expect(find.textContaining('Baseline: 88 pts'), findsOneWidget);
      expect(find.textContaining('90 pts'), findsNothing);
    });

    testWidgets(
      '8. Progress history distinguishes incomplete attempts with badge',
      (tester) async {
        tester.view.physicalSize = const Size(1080, 2400);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final now = DateTime.now();
        final incomplete = AssessmentResult(
          id: 'rx-inc',
          userId: 'u1',
          type: 'Reaction',
          rawMetric: 0.0,
          metricUnit: 'ms',
          normalizedScore: 0.0,
          performanceRating: 'Incomplete',
          strengthHighlight: 'Incomplete',
          focusArea: 'Latency',
          timestamp: now,
          timingMethod: 'touchscreen_visual_stimulus',
          timeoutCount: 5,
        );

        expect(incomplete.isIncomplete, isTrue);

        final demoAuth = AuthService();
        demoAuth.enableExplicitDemoMode();
        demoAuth.recordDemoAssessment(incomplete);

        await tester.pumpWidget(
          ChangeNotifierProvider<AuthService>.value(
            value: demoAuth,
            child: const MaterialApp(
              home: ProgressTrackingScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('INCOMPLETE'), findsOneWidget);
        expect(find.text('Incomplete Attempt'), findsOneWidget);
        expect(find.textContaining('Incomplete'), findsWidgets);
      },
    );
  });

  group('AI Coach and Training Plan Data Protection Tests', () {
    final testProfile = AthleteProfile(
      id: 'athlete-1',
      email: 'a@b.com',
      name: 'Taylor',
      age: 22,
      gender: 'Male',
      height: 180,
      weight: 75,
      preferredSport: 'Football',
      fitnessLevel: 'Advanced',
      athleticGoal: 'Speed',
      createdAt: DateTime.now(),
      overallScore: 80.0,
      attributeScores: {
        'Speed': 80.0,
        'Agility': 80.0,
        'Reaction': 80.0,
        'Endurance': 80.0,
        'Balance': 80.0,
      },
    );

    test('9. AI Coach system prompt excludes incomplete official metrics', () {
      final now = DateTime.now();
      final history = [
        AssessmentResult(
          id: 'reaction-inc',
          userId: 'athlete-1',
          type: 'Reaction',
          rawMetric: 0.0,
          metricUnit: 'ms',
          normalizedScore: 0.0,
          performanceRating: 'Incomplete',
          strengthHighlight: 'Incomplete',
          focusArea: 'Latency',
          timestamp: now,
          timingMethod: 'touchscreen_visual_stimulus',
          timeoutCount: 5,
        ),
      ];

      final prompt = AICoachService.buildSystemPrompt(
        profile: testProfile,
        history: history,
      );

      // Must never claim official Reaction is 0.0 ms or score 0/100
      expect(prompt, isNot(contains('Reaction: 0.0 ms (Score: 0/100)')));
      expect(prompt, contains('Recent Incomplete Practice Attempts'));
      expect(
        prompt,
        contains('Incomplete (5 timeouts, not counted in baseline)'),
      );
    });

    test('10. AI Coach fallback ignores ineligible records', () {
      final now = DateTime.now();
      final unassessedProfile = AthleteProfile(
        id: 'u2',
        email: 'u2@b.com',
        name: 'Alex',
        age: 20,
        gender: 'Female',
        height: 165,
        weight: 60,
        preferredSport: 'Soccer',
        fitnessLevel: 'Beginner',
        athleticGoal: 'Agility',
        createdAt: now,
        overallScore: 0.0,
      );

      final history = [
        // Incomplete Reaction attempt
        AssessmentResult(
          id: 'r1',
          userId: 'u2',
          type: 'Reaction',
          rawMetric: 0.0,
          metricUnit: 'ms',
          normalizedScore: 0.0,
          performanceRating: 'Incomplete',
          strengthHighlight: 'Incomplete',
          focusArea: 'Latency',
          timestamp: now,
          timingMethod: 'touchscreen_visual_stimulus',
          timeoutCount: 5,
        ),
        // Unverified Solo Speed
        AssessmentResult(
          id: 's1',
          userId: 'u2',
          type: 'Speed',
          rawMetric: 4.15,
          metricUnit: 's',
          normalizedScore: 85.0,
          performanceRating: 'Good',
          strengthHighlight: 'Speed',
          focusArea: 'Drive',
          timestamp: now,
          timingMethod: 'runner_self_timed_30m',
        ),
      ];

      final response = AICoachService.generateRuleBasedResponse(
        userPrompt: 'Analyze my performance',
        profile: unassessedProfile,
        history: history,
      );

      // Ineligible records cannot create verified baseline
      expect(
        response.text,
        contains("haven't completed any verified athletic assessments yet"),
      );
    });

    test(
      '11 & 12. Training regeneration selects latest eligible result and older cannot overwrite newer',
      () {
        final now = DateTime.now();
        final olderDate = now.subtract(const Duration(days: 7));
        final newerDate = now.subtract(const Duration(days: 1));

        final history = [
          // Newer eligible result: Speed 95
          AssessmentResult(
            id: 'speed-newer',
            userId: 'u1',
            type: 'Speed',
            rawMetric: 3.90,
            metricUnit: 'seconds',
            normalizedScore: 95.0,
            performanceRating: 'Elite',
            strengthHighlight: 'Burst',
            focusArea: 'Finish',
            timestamp: newerDate,
            timingMethod: 'coach_stopwatch_30m',
          ),
          // Older eligible result: Speed 70
          AssessmentResult(
            id: 'speed-older',
            userId: 'u1',
            type: 'Speed',
            rawMetric: 4.50,
            metricUnit: 'seconds',
            normalizedScore: 70.0,
            performanceRating: 'Average',
            strengthHighlight: 'Sprint',
            focusArea: 'Drive',
            timestamp: olderDate,
            timingMethod: 'coach_stopwatch_30m',
          ),
          // Incomplete newer attempt: Reaction 0
          AssessmentResult(
            id: 'reaction-inc',
            userId: 'u1',
            type: 'Reaction',
            rawMetric: 0.0,
            metricUnit: 'ms',
            normalizedScore: 0.0,
            performanceRating: 'Incomplete',
            strengthHighlight: 'Incomplete',
            focusArea: 'Latency',
            timestamp: now,
            timingMethod: 'touchscreen_visual_stimulus',
            timeoutCount: 5,
          ),
        ];

        // Simulate chronological collection in training_plan_screen
        final sortedHistory = List<AssessmentResult>.from(history)
          ..sort((a, b) => b.timestamp.compareTo(a.timestamp));
        final Map<String, double> latestHistoryScores = {};
        for (final res in sortedHistory) {
          if (res.isEligibleForOfficialAnalytics &&
              !latestHistoryScores.containsKey(res.type)) {
            latestHistoryScores[res.type] = res.normalizedScore;
          }
        }

        // Latest eligible Speed score (95.0) is chosen, older 70.0 did not overwrite it
        expect(latestHistoryScores['Speed'], 95.0);
        // Incomplete reaction (0.0) was excluded
        expect(latestHistoryScores.containsKey('Reaction'), isFalse);
      },
    );
  });

  // ─────────────────────────────────────────────────────────────────────────
  // H1: Profile update guard — applyAssessmentToProfile must reject Incomplete
  // These tests verify the FirestoreService static helper that backs the guard.
  // ─────────────────────────────────────────────────────────────────────────
  group('H1: Profile update guard — applyAssessmentToProfile', () {
    // Minimal profile with a pre-existing Speed score of 80.0.
    AthleteProfile baseProfile() => AthleteProfile(
          id: 'guard-test-user',
          email: 'guard@athleteiq.test',
          name: 'Guard Athlete',
          age: 22,
          gender: 'Female',
          height: 175.0,
          weight: 70.0,
          preferredSport: 'Track',
          fitnessLevel: 'Intermediate',
          athleticGoal: 'Performance',
          overallScore: 80.0,
          attributeScores: {'Speed': 80.0},
          createdAt: DateTime(2026, 1, 1),
        );

    test('Incomplete Cooper result returns null — profile scores unchanged', () {
      final profile = baseProfile();
      final incompleteCooper = AssessmentResult(
        id: 'cooper-inc-guard',
        userId: 'guard-test-user',
        type: 'Endurance',
        rawMetric: 1400.0, // distance preserved for diagnostics
        metricUnit: 'm',
        normalizedScore: 0.0,
        performanceRating: 'Incomplete',
        strengthHighlight: 'Cooper run stopped early (719 s / 720 s)',
        focusArea: 'Complete the full 12-minute Cooper run',
        timestamp: DateTime(2026, 11, 1),
        timingMethod: 'gps_assisted_cooper_12min',
        enduranceProtocol: 'cooper',
        enduranceDurationSeconds: 719.0,
      );

      expect(incompleteCooper.isIncomplete, isTrue);

      // applyAssessmentToProfile must return null for Incomplete results.
      final updated = FirestoreService.applyAssessmentToProfile(
        profile,
        incompleteCooper,
      );
      expect(updated, isNull,
          reason: 'Incomplete Cooper must not update profile scores');
    });

    test('Incomplete Reaction result returns null — profile scores unchanged', () {
      final profile = baseProfile();
      final incompleteReaction = AssessmentResult(
        id: 'reaction-inc-guard',
        userId: 'guard-test-user',
        type: 'Reaction',
        rawMetric: 0.0,
        metricUnit: 'ms',
        normalizedScore: 0.0,
        performanceRating: 'Incomplete',
        strengthHighlight: 'Reaction assessment incomplete (5 timeouts)',
        focusArea: 'Visual anticipation',
        timestamp: DateTime(2026, 11, 1),
        timingMethod: 'touchscreen_visual_stimulus',
        timeoutCount: 5,
      );

      final updated = FirestoreService.applyAssessmentToProfile(
        profile,
        incompleteReaction,
      );
      expect(updated, isNull,
          reason: 'Incomplete Reaction must not update profile scores');
    });

    test('Completed valid Speed result updates profile scores', () {
      final profile = baseProfile();
      final validSpeed = AssessmentResult(
        id: 'speed-valid-guard',
        userId: 'guard-test-user',
        type: 'Speed',
        rawMetric: 4.1,
        metricUnit: 's',
        normalizedScore: 90.0,
        performanceRating: 'Excellent',
        strengthHighlight: 'Sprint power',
        focusArea: 'Drive phase',
        timestamp: DateTime(2026, 11, 1),
        timingMethod: 'coach_stopwatch_30m',
      );

      final updated = FirestoreService.applyAssessmentToProfile(
        profile,
        validSpeed,
      );
      expect(updated, isNotNull,
          reason: 'Complete valid Speed must update profile');
      expect(updated!.attributeScores['Speed'], 90.0);
      expect(updated.overallScore, greaterThan(0.0));
    });
  });
}
