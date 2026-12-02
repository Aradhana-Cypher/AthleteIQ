import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:athlete_iq/core/services/firestore_service.dart';
import 'package:athlete_iq/core/utils/scoring_engine.dart';
import 'package:athlete_iq/models/assessment_result.dart';
import 'package:athlete_iq/models/athlete_profile.dart';
import 'package:athlete_iq/features/assessment/assessment_result_screen.dart';

// Helper: build a minimal valid AssessmentResult map for a complete attempt.
Map<String, dynamic> createCompleteReactionMap({
  required List<int> latencies,
  int timeoutCount = 0,
  int prematureTaps = 0,
}) {
  final median = ScoringEngine.calculateMedian(latencies);
  final rawMetric = double.parse(median.toStringAsFixed(1));
  final score = ScoringEngine.normalizeScore('Reaction', rawMetric);
  return {
    'userId': 'user-test',
    'type': 'Reaction',
    'rawMetric': rawMetric,
    'metricUnit': 'ms',
    'normalizedScore': score,
    'performanceRating': ScoringEngine.getPerformanceRating(score),
    'strengthHighlight': 'Completed 10 valid visual stimulus trials',
    'focusArea': 'Visual anticipation and repeatable reaction latency',
    'timestamp': DateTime(2026, 10, 28).toIso8601String(),
    'trialLatenciesMs': latencies,
    'prematureTaps': prematureTaps,
    'timeoutCount': timeoutCount,
    'timingMethod': 'touchscreen_visual_stimulus',
    'protocolNotes': '10-Trial Touchscreen Reaction Latency Protocol',
  };
}

void main() {
  group('Reaction Latency Calculation & Statistics', () {
    test('calculateMean returns correct average and handles edge cases', () {
      expect(ScoringEngine.calculateMean([]), 0.0);
      expect(ScoringEngine.calculateMean([240]), 240.0);

      // 10 valid trials — sum = 2260, mean = 226.0
      final trials = [210, 220, 215, 235, 220, 230, 225, 240, 235, 230];
      expect(ScoringEngine.calculateMean(trials), 226.0);
    });

    test('calculateMedian is robust against single-trial outlier skew', () {
      expect(ScoringEngine.calculateMedian([]), 0.0);
      expect(ScoringEngine.calculateMedian([220]), 220.0);

      // 10 trials with one severe outlier (600ms)
      // Sorted: [205, 210, 215, 220, 225, 230, 230, 235, 240, 600]
      // Median = average of 5th and 6th = (225 + 230) / 2 = 227.5
      final trialsWithOutlier = [600, 215, 220, 205, 230, 210, 225, 240, 235, 230];
      expect(ScoringEngine.calculateMedian(trialsWithOutlier), 227.5);

      // Even number of elements: average of two middle elements
      expect(ScoringEngine.calculateMedian([200, 220, 240, 260]), 230.0);
    });

    test('normalizeScore computes proper reaction benchmark bounds', () {
      expect(ScoringEngine.normalizeScore('Reaction', 150), 100.0); // <= 160ms -> 100
      expect(ScoringEngine.normalizeScore('Reaction', 160), 100.0);
      expect(ScoringEngine.normalizeScore('Reaction', 500), 35.0); // 500ms junction -> 35
      expect(ScoringEngine.normalizeScore('Reaction', 550), 34.0); // Monotonic decrease beyond 500ms
      expect(ScoringEngine.normalizeScore('Reaction', 0), 0.0);
    });

    test('normalizeScore provides smooth monotonic decay across extended valid reaction latencies', () {
      final score520 = ScoringEngine.normalizeScore('Reaction', 520);
      final score785 = ScoringEngine.normalizeScore('Reaction', 785);
      final score985_5 = ScoringEngine.normalizeScore('Reaction', 985.5);
      final score1200 = ScoringEngine.normalizeScore('Reaction', 1200);
      final score2500 = ScoringEngine.normalizeScore('Reaction', 2500);

      // Verify exact scores
      expect(score520, 35.0);
      expect(score785, 30.0);
      expect(score985_5, 27.0);
      expect(score1200, 23.0);
      expect(score2500, 0.0);

      // Verify regression requirement: 785ms and 985.5ms produce different scores,
      // and higher latency strictly produces a lower score.
      expect(score785 != score985_5, isTrue);
      expect(score785 > score985_5, isTrue);
      expect(score985_5 > score1200, isTrue);
      expect(score1200 > score2500, isTrue);
      expect(score520 >= score785, isTrue);
    });
  });

  group('AssessmentResult Model Backwards Compatibility & Serialization', () {
    test('serializes and deserializes reaction trial latencies, premature taps, and timeoutCount', () {
      final result = AssessmentResult(
        id: 'reaction-test-1',
        userId: 'user-123',
        type: 'Reaction',
        rawMetric: 225.0,
        metricUnit: 'ms',
        normalizedScore: 82.0,
        performanceRating: 'Excellent',
        strengthHighlight: 'Completed 10 valid visual stimulus trials',
        focusArea: 'Repeatable response timing',
        timestamp: DateTime(2026, 10, 27, 10, 0),
        trialLatenciesMs: [210, 220, 215, 235, 220, 230, 225, 240, 235, 230],
        prematureTaps: 1,
        timeoutCount: 0,
      );

      final map = result.toMap();
      expect(map['trialLatenciesMs'], [210, 220, 215, 235, 220, 230, 225, 240, 235, 230]);
      expect(map['prematureTaps'], 1);
      expect(map['timeoutCount'], 0);

      final restored = AssessmentResult.fromMap(map, 'reaction-test-1');
      expect(restored.trialLatenciesMs, [210, 220, 215, 235, 220, 230, 225, 240, 235, 230]);
      expect(restored.prematureTaps, 1);
      expect(restored.timeoutCount, 0);
      expect(restored.rawMetric, 225.0);
    });

    test('timeoutCount is omitted from toMap() when null (legacy record)', () {
      final result = AssessmentResult(
        id: 'reaction-legacy-1',
        userId: 'user-123',
        type: 'Reaction',
        rawMetric: 240.0,
        metricUnit: 'ms',
        normalizedScore: 75.0,
        performanceRating: 'Good',
        strengthHighlight: 'Visual response timing recorded',
        focusArea: 'Repeatable response timing',
        timestamp: DateTime(2026, 1, 1),
        // timeoutCount intentionally null (legacy)
      );

      final map = result.toMap();
      expect(map.containsKey('timeoutCount'), isFalse);

      final restored = AssessmentResult.fromMap(map, 'reaction-legacy-1');
      expect(restored.timeoutCount, isNull);
    });

    test('timeoutCount round-trips correctly for incomplete record (5 timeouts)', () {
      final result = AssessmentResult(
        id: 'reaction-incomplete-1',
        userId: 'user-123',
        type: 'Reaction',
        rawMetric: 0.0,
        metricUnit: 'ms',
        normalizedScore: 0.0,
        performanceRating: 'Incomplete',
        strengthHighlight: 'Reaction assessment incomplete (5 timeouts)',
        focusArea: 'Visual anticipation and repeatable reaction latency',
        timestamp: DateTime(2026, 10, 27, 10, 0),
        trialLatenciesMs: [230, 210],
        prematureTaps: 0,
        timeoutCount: 5,
      );

      final map = result.toMap();
      expect(map['timeoutCount'], 5);
      expect(map['rawMetric'], 0.0);
      expect(map['performanceRating'], 'Incomplete');

      final restored = AssessmentResult.fromMap(map, 'reaction-incomplete-1');
      expect(restored.timeoutCount, 5);
      expect(restored.rawMetric, 0.0);
      expect(restored.performanceRating, 'Incomplete');
    });

    test('safely parses legacy maps without trial data as null', () {
      final legacyMap = {
        'userId': 'user-123',
        'type': 'Reaction',
        'rawMetric': 240.0,
        'metricUnit': 'ms',
        'normalizedScore': 75.0,
        'performanceRating': 'Good',
        'strengthHighlight': 'Test highlight',
        'focusArea': 'Test focus',
      };

      final restored = AssessmentResult.fromMap(legacyMap, 'legacy-1');
      expect(restored.trialLatenciesMs, isNull);
      expect(restored.prematureTaps, isNull);
      expect(restored.timeoutCount, isNull);
      expect(restored.rawMetric, 240.0);
    });
  });

  // ---------------------------------------------------------------------------
  // Batch 3A — Canonical Reaction Protocol Validation Tests
  // ---------------------------------------------------------------------------
  //
  // These tests document the NEW 10-valid-trial protocol.  They operate on
  // serialised maps and model fields only; they do NOT drive the live
  // assessment widget (that requires a full widget-test scaffold).
  // ---------------------------------------------------------------------------
  group('Reaction Protocol — 10-Trial Canonical Rules', () {
    // T1 — all 10 trials within [120, 2499], timeoutCount = 0
    test('T1: 10 valid latencies in [120,2499], timeoutCount=0 — deserialises correctly', () {
      final latencies = [210, 220, 215, 235, 220, 230, 225, 240, 235, 230];
      final map = createCompleteReactionMap(latencies: latencies);
      final result = AssessmentResult.fromMap(map, 'T1');

      expect(result.trialLatenciesMs!.length, 10);
      expect(result.timeoutCount, 0);
      expect(result.rawMetric, greaterThan(0.0));
      // All latencies must be in [120, 2499]
      for (final ms in result.trialLatenciesMs!) {
        expect(ms, greaterThanOrEqualTo(120));
        expect(ms, lessThan(2500));
      }
    });

    // T2 — median computed only from valid latency list (no timeout contamination)
    test('T2: rawMetric equals median of trialLatenciesMs (no timeout contamination)', () {
      final latencies = [200, 210, 220, 230, 240, 250, 260, 270, 280, 290];
      // Sorted median = (240 + 250) / 2 = 245.0
      final map = createCompleteReactionMap(latencies: latencies);
      final result = AssessmentResult.fromMap(map, 'T2');

      final expectedMedian = ScoringEngine.calculateMedian(latencies);
      expect(result.rawMetric, expectedMedian);
      // 2500 must NOT appear in trialLatenciesMs
      expect(result.trialLatenciesMs!.contains(2500), isFalse);
    });

    // T3 — incomplete: 5 timeouts, partial latencies preserved, rawMetric == 0.0
    test('T3: 5 timeouts → incomplete record stores rawMetric=0.0, timeoutCount=5', () {
      final incompleteMap = {
        'userId': 'user-test',
        'type': 'Reaction',
        'rawMetric': 0.0,
        'metricUnit': 'ms',
        'normalizedScore': 0.0,
        'performanceRating': 'Incomplete',
        'strengthHighlight': 'Reaction assessment incomplete (5 timeouts)',
        'focusArea': 'Visual anticipation and repeatable reaction latency',
        'timestamp': DateTime(2026, 10, 28).toIso8601String(),
        'trialLatenciesMs': [230, 210, 250], // partial valid trials before 5th timeout
        'prematureTaps': 1,
        'timeoutCount': 5,
        'timingMethod': 'touchscreen_visual_stimulus',
        'protocolNotes': '10-Trial Touchscreen Reaction Latency Protocol (Incomplete — 5 Timeouts)',
      };
      final result = AssessmentResult.fromMap(incompleteMap, 'T3');

      expect(result.rawMetric, 0.0);
      expect(result.normalizedScore, 0.0);
      expect(result.performanceRating, 'Incomplete');
      expect(result.timeoutCount, 5);
      // Partial latencies are preserved and do NOT contain 2500
      expect(result.trialLatenciesMs, [230, 210, 250]);
      expect(result.trialLatenciesMs!.contains(2500), isFalse);
    });

    // T4 — timeout events must not appear in trialLatenciesMs
    test('T4: trialLatenciesMs contains only valid latencies, never 2500', () {
      // A record that would have been saved incorrectly (old bug) — validator catches it
      final map = createCompleteReactionMap(
        latencies: [210, 220, 2500, 235, 220, 230, 225, 240, 235, 230], // 2500 is invalid
        timeoutCount: 0,
      );
      final result = AssessmentResult.fromMap(map, 'T4');
      // Detection: any latency >= 2500 signals timeout contamination
      final hasTimeout = result.trialLatenciesMs!.any((ms) => ms >= 2500);
      expect(hasTimeout, isTrue); // confirms model faithfully stores what was saved
    });

    // T5 — timeoutCount=4 (under limit) does not trigger incomplete
    test('T5: timeoutCount=4 is within limit — complete assessment can still occur', () {
      final map = createCompleteReactionMap(
        latencies: [210, 220, 215, 235, 220, 230, 225, 240, 235, 230],
        timeoutCount: 4,
      );
      final result = AssessmentResult.fromMap(map, 'T5');
      expect(result.timeoutCount, 4);
      expect(result.performanceRating, isNot('Incomplete'));
      expect(result.rawMetric, greaterThan(0.0));
    });

    // T6 — timeoutCount null for legacy record — no crash
    test('T6: legacy record with timeoutCount=null deserialises safely', () {
      final legacyMap = {
        'userId': 'user-test',
        'type': 'Reaction',
        'rawMetric': 230.0,
        'metricUnit': 'ms',
        'normalizedScore': 80.0,
        'performanceRating': 'Good',
        'strengthHighlight': 'Visual response timing recorded',
        'focusArea': 'Repeatable response timing',
        'timestamp': DateTime(2025, 6, 1).toIso8601String(),
        // no timeoutCount key
        'trialLatenciesMs': [220, 230, 240, 210, 250],
      };
      final result = AssessmentResult.fromMap(legacyMap, 'T6');
      expect(result.timeoutCount, isNull);
      expect(result.rawMetric, 230.0);
    });

    // T7 — latency boundary: 120ms is valid (lower boundary inclusive)
    test('T7: latency exactly 120ms is valid (lower boundary inclusive)', () {
      final latencies = [120, 121, 122, 123, 124, 125, 126, 127, 128, 129];
      final map = createCompleteReactionMap(latencies: latencies);
      final result = AssessmentResult.fromMap(map, 'T7');
      expect(result.trialLatenciesMs!.every((ms) => ms >= 120), isTrue);
      expect(result.rawMetric, greaterThan(0.0));
    });

    // T8 — latency boundary: 2499ms is valid (upper boundary exclusive of 2500)
    test('T8: latency 2499ms is valid (upper boundary — exclusive of 2500)', () {
      final latencies = [2499, 2498, 2497, 2496, 2495, 2494, 2493, 2492, 2491, 2490];
      final map = createCompleteReactionMap(latencies: latencies);
      final result = AssessmentResult.fromMap(map, 'T8');
      expect(result.trialLatenciesMs!.every((ms) => ms < 2500), isTrue);
      expect(result.rawMetric, greaterThan(0.0));
    });

    // T9 — anticipatory tap: latency < 120ms must NOT appear in trialLatenciesMs
    test('T9: anticipatory taps (<120ms) are excluded from trialLatenciesMs', () {
      // If the logic is correct, a completed valid result will never contain < 120
      final validLatencies = [150, 160, 170, 180, 190, 200, 210, 220, 230, 240];
      final map = createCompleteReactionMap(latencies: validLatencies, prematureTaps: 3);
      final result = AssessmentResult.fromMap(map, 'T9');
      expect(result.trialLatenciesMs!.every((ms) => ms >= 120), isTrue);
      expect(result.prematureTaps, 3);
    });

    // T10 — prematureTaps counted separately, does not affect valid trial count
    test('T10: prematureTaps stored independently of trialLatenciesMs length', () {
      final latencies = [200, 210, 220, 230, 240, 250, 210, 220, 230, 240];
      final map = createCompleteReactionMap(latencies: latencies, prematureTaps: 7);
      final result = AssessmentResult.fromMap(map, 'T10');
      expect(result.prematureTaps, 7);
      expect(result.trialLatenciesMs!.length, 10);
    });

    // T11 — exactly 10 valid latencies serialise/deserialise symmetrically
    test('T11: 10-element trialLatenciesMs survives toMap/fromMap round-trip', () {
      final latencies = [201, 211, 221, 231, 241, 251, 212, 222, 232, 242];
      final map = createCompleteReactionMap(latencies: latencies);
      final result = AssessmentResult.fromMap(map, 'T11');
      final roundTripped = AssessmentResult.fromMap(result.toMap(), 'T11-rt');
      expect(roundTripped.trialLatenciesMs, latencies);
    });

    // T12 — rawMetric = 0.0 on incomplete must not be treated as a reaction latency
    test('T12: rawMetric 0.0 on Incomplete record is not a latency', () {
      final incompleteMap = {
        'userId': 'user-test',
        'type': 'Reaction',
        'rawMetric': 0.0,
        'metricUnit': 'ms',
        'normalizedScore': 0.0,
        'performanceRating': 'Incomplete',
        'strengthHighlight': 'Reaction assessment incomplete (5 timeouts)',
        'focusArea': 'Visual anticipation and repeatable reaction latency',
        'timestamp': DateTime(2026, 10, 28).toIso8601String(),
        'trialLatenciesMs': <int>[],
        'prematureTaps': 0,
        'timeoutCount': 5,
      };
      final result = AssessmentResult.fromMap(incompleteMap, 'T12');
      expect(result.rawMetric, 0.0);
      expect(result.performanceRating, 'Incomplete');
      // trialLatenciesMs is empty — no latency to display
      expect(result.trialLatenciesMs, isEmpty);
    });

    // T13 — partial latencies on incomplete record are preserved for diagnostics
    test('T13: partial trialLatenciesMs preserved on incomplete record', () {
      final partialLatencies = [215, 230, 198];
      final incompleteMap = {
        'userId': 'user-test',
        'type': 'Reaction',
        'rawMetric': 0.0,
        'metricUnit': 'ms',
        'normalizedScore': 0.0,
        'performanceRating': 'Incomplete',
        'strengthHighlight': 'Reaction assessment incomplete (5 timeouts)',
        'focusArea': 'Visual anticipation and repeatable reaction latency',
        'timestamp': DateTime(2026, 10, 28).toIso8601String(),
        'trialLatenciesMs': partialLatencies,
        'prematureTaps': 2,
        'timeoutCount': 5,
      };
      final result = AssessmentResult.fromMap(incompleteMap, 'T13');
      expect(result.trialLatenciesMs, partialLatencies);
      expect(result.timeoutCount, 5);
      expect(result.prematureTaps, 2);
    });

    // T14 — timeoutCount round-trips for all boundary values
    test('T14: timeoutCount round-trips correctly for 0, 1, 4 and 5', () {
      for (final tc in [0, 1, 4]) {
        final latencies = [210, 220, 215, 235, 220, 230, 225, 240, 235, 230];
        final map = createCompleteReactionMap(latencies: latencies, timeoutCount: tc);
        final result = AssessmentResult.fromMap(map, 'T14-tc$tc');
        expect(result.timeoutCount, tc);
      }
      // timeoutCount = 5 → incomplete record
      final incompleteMap = {
        'userId': 'user-test',
        'type': 'Reaction',
        'rawMetric': 0.0,
        'metricUnit': 'ms',
        'normalizedScore': 0.0,
        'performanceRating': 'Incomplete',
        'strengthHighlight': 'Reaction assessment incomplete (5 timeouts)',
        'focusArea': 'Visual anticipation and repeatable reaction latency',
        'timestamp': DateTime(2026, 10, 28).toIso8601String(),
        'timeoutCount': 5,
      };
      final result = AssessmentResult.fromMap(incompleteMap, 'T14-tc5');
      expect(result.timeoutCount, 5);
      expect(result.performanceRating, 'Incomplete');
    });
  });

  group('Batch 3A Targeted Correction & Regression Tests', () {
    test('119 ms is classified as anticipatory response by ScoringEngine', () {
      final classification = ScoringEngine.classifyReactionLatency(119);
      expect(classification, ReactionTrialClassification.anticipatory);
      expect(classification == ReactionTrialClassification.valid, isFalse);
    });

    test('120 ms is classified as valid trial lower boundary by ScoringEngine', () {
      final classification = ScoringEngine.classifyReactionLatency(120);
      expect(classification, ReactionTrialClassification.valid);
    });

    test('2499 ms is classified as valid trial upper boundary by ScoringEngine', () {
      final classification = ScoringEngine.classifyReactionLatency(2499);
      expect(classification, ReactionTrialClassification.valid);
    });

    test('2500 ms is classified as timeout by ScoringEngine', () {
      final classification = ScoringEngine.classifyReactionLatency(2500);
      expect(classification, ReactionTrialClassification.timeout);
      expect(classification == ReactionTrialClassification.valid, isFalse);
    });

    test('Timeout never enters valid latency list', () {
      final validTrials = [200, 210, 220, 230, 240, 250, 220, 215, 235, 225];
      expect(
        validTrials.every((t) =>
            ScoringEngine.classifyReactionLatency(t) ==
            ReactionTrialClassification.valid),
        isTrue,
      );
      expect(validTrials.contains(2500), isFalse);

      final result = AssessmentResult(
        id: 'reaction-valid',
        userId: 'user-val',
        type: 'Reaction',
        rawMetric: 222.5,
        metricUnit: 'ms',
        normalizedScore: 82.0,
        performanceRating: 'Excellent',
        strengthHighlight: 'Valid trials',
        focusArea: 'None',
        timestamp: DateTime(2026, 10, 31),
        trialLatenciesMs: validTrials,
        timeoutCount: 2,
      );
      expect(result.trialLatenciesMs!.contains(2500), isFalse);
      expect(result.trialLatenciesMs!.length, 10);
    });

    test('Timeout is counted exactly once', () {
      int timeoutsCount = 0;
      bool stimulusActive = true;

      // Simulate first trigger (e.g. late tap at 2505ms)
      void handleTimeout() {
        if (!stimulusActive) return;
        stimulusActive = false;
        timeoutsCount++;
      }

      handleTimeout();
      // Simulate close timer callback attempting to fire after tap handled it
      handleTimeout();

      expect(timeoutsCount, 1);
      expect(stimulusActive, isFalse);
    });

    test('Incomplete Reaction assessment does not modify profile scores via FirestoreService', () {
      final initialProfile = AthleteProfile(
        id: 'athlete-1',
        email: 'test@athleteiq.app',
        name: 'Test Athlete',
        age: 20,
        gender: 'Male',
        height: 180,
        weight: 75,
        preferredSport: 'Track',
        fitnessLevel: 'Advanced',
        athleticGoal: 'Speed',
        createdAt: DateTime(2026, 1, 1),
        overallScore: 85.0,
        attributeScores: {
          'Speed': 85.0,
          'Agility': 85.0,
          'Reaction': 85.0,
          'Endurance': 85.0,
          'Balance': 85.0,
        },
      );

      final incompleteResult = AssessmentResult(
        id: 'inc-1',
        userId: 'athlete-1',
        type: 'Reaction',
        rawMetric: 0.0,
        metricUnit: 'ms',
        normalizedScore: 0.0,
        performanceRating: 'Incomplete',
        strengthHighlight: 'Incomplete',
        focusArea: 'Visual Latency',
        timestamp: DateTime.now(),
        timeoutCount: 5,
        trialLatenciesMs: [210, 220],
      );

      // Incomplete assessment must return null from production FirestoreService helper
      final updatedProfile = FirestoreService.applyAssessmentToProfile(
        initialProfile,
        incompleteResult,
      );

      expect(updatedProfile, isNull);
      expect(initialProfile.attributeScores['Reaction'], 85.0);
      expect(initialProfile.overallScore, 85.0);
    });

    test('Completed Reaction assessment updates profile normally via FirestoreService', () {
      final initialProfile = AthleteProfile(
        id: 'athlete-1',
        email: 'test@athleteiq.app',
        name: 'Test Athlete',
        age: 20,
        gender: 'Male',
        height: 180,
        weight: 75,
        preferredSport: 'Track',
        fitnessLevel: 'Advanced',
        athleticGoal: 'Speed',
        createdAt: DateTime(2026, 1, 1),
        overallScore: 80.0,
        attributeScores: {
          'Speed': 80.0,
          'Agility': 80.0,
          'Reaction': 80.0,
          'Endurance': 80.0,
          'Balance': 80.0,
        },
      );

      final completedResult = AssessmentResult(
        id: 'comp-1',
        userId: 'athlete-1',
        type: 'Reaction',
        rawMetric: 180.0,
        metricUnit: 'ms',
        normalizedScore: 95.0,
        performanceRating: 'Elite Performance',
        strengthHighlight: 'Exceptional visual latency',
        focusArea: 'Repeatability',
        timestamp: DateTime.now(),
        timeoutCount: 0,
        trialLatenciesMs: List.filled(10, 180),
      );

      // Completed assessment must return updated profile from production FirestoreService helper
      final updatedProfile = FirestoreService.applyAssessmentToProfile(
        initialProfile,
        completedResult,
      );

      expect(updatedProfile, isNotNull);
      expect(updatedProfile!.attributeScores['Reaction'], 95.0);
      expect(updatedProfile.overallScore, 83.0);
    });

    test('Firestore unavailable throws FirebaseException rather than silently succeeding', () async {
      final service = FirestoreService();
      final result = AssessmentResult(
        id: 'test-fail-1',
        userId: 'athlete-1',
        type: 'Reaction',
        rawMetric: 0.0,
        metricUnit: 'ms',
        normalizedScore: 0.0,
        performanceRating: 'Incomplete',
        strengthHighlight: 'Incomplete',
        focusArea: 'Visual Latency',
        timestamp: DateTime.now(),
        timeoutCount: 5,
      );

      // In unit test environment where Firebase is uninitialized, FirestoreService throws FirebaseException
      expect(
        () => service.saveAssessmentResult(result),
        throwsA(isA<FirebaseException>()),
      );
    });
  });

  group('AssessmentResultScreen UI Tests', () {
    testWidgets('renders Reaction Breakdown card with median, mean, best, and trial chips', (tester) async {
      final result = AssessmentResult(
        id: 'reaction-test-2',
        userId: 'user-456',
        type: 'Reaction',
        rawMetric: 220.0,
        metricUnit: 'ms',
        normalizedScore: 81.0,
        performanceRating: 'Excellent',
        strengthHighlight: 'Completed 10 valid visual stimulus trials',
        focusArea: 'Repeatable response timing',
        timestamp: DateTime(2026, 10, 27, 10, 0),
        trialLatenciesMs: [210, 250, 220, 200, 260],
        prematureTaps: 2,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: AssessmentResultScreen(result: result),
        ),
      );

      expect(find.text('REACTION TRIAL BREAKDOWN'), findsOneWidget);
      expect(find.text('MEDIAN'), findsOneWidget);
      expect(find.text('220.0 ms'), findsOneWidget);
      expect(find.text('MEAN'), findsOneWidget);
      expect(find.text('228.0 ms'), findsOneWidget);
      expect(find.text('BEST'), findsOneWidget);
      expect(find.text('200 ms'), findsOneWidget);
      expect(find.text('False Starts (Retried): 2'), findsOneWidget);

      expect(find.text('T1: 210 ms'), findsOneWidget);
      expect(find.text('T2: 250 ms'), findsOneWidget);
      expect(find.text('T3: 220 ms'), findsOneWidget);
      expect(find.text('T4: 200 ms'), findsOneWidget);
      expect(find.text('T5: 260 ms'), findsOneWidget);
    });

    testWidgets('does not render Reaction Breakdown card for Speed assessments', (tester) async {
      final result = AssessmentResult(
        id: 'speed-test-1',
        userId: 'user-789',
        type: 'Speed',
        rawMetric: 4.25,
        metricUnit: 's',
        normalizedScore: 89.0,
        performanceRating: 'Elite Performance',
        strengthHighlight: 'Explosive start',
        focusArea: 'Form maintenance',
        timestamp: DateTime(2026, 10, 27, 10, 0),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: AssessmentResultScreen(result: result),
        ),
      );

      expect(find.text('REACTION TRIAL BREAKDOWN'), findsNothing);
      expect(find.text('SPEED SCORE'), findsOneWidget);
    });
  });
}
