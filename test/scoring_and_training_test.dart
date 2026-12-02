import 'package:flutter_test/flutter_test.dart';
import 'package:athlete_iq/core/utils/scoring_engine.dart';
import 'package:athlete_iq/core/utils/training_generator.dart';

void main() {
  group('ScoringEngine', () {
    test('normalizes lower-is-better and higher-is-better assessments', () {
      expect(ScoringEngine.normalizeScore('Speed', 3.6), 100);
      expect(ScoringEngine.normalizeScore('Speed', 7.5), 35);
      expect(ScoringEngine.normalizeScore('Reaction', 500), 35);
      expect(ScoringEngine.normalizeScore('Endurance', 30), 30);
      expect(ScoringEngine.normalizeScore('Balance', 60), 100);
    });

    test('calculates the documented weighted overall score', () {
      final score = ScoringEngine.calculateOverallScore({
        'Speed': 100,
        'Agility': 80,
        'Reaction': 60,
        'Endurance': 40,
        'Balance': 20,
      });

      expect(score, 62);
    });
  });

  test(
    'TrainingGenerator targets the two lowest attributes in its schedule',
    () {
      final plan = TrainingGenerator.generatePlan(
        userId: 'athlete-1',
        attributeScores: {
          'Speed': 88,
          'Agility': 45,
          'Reaction': 75,
          'Endurance': 55,
          'Balance': 70,
        },
        fitnessLevel: 'Intermediate',
        athleticGoal: 'Improve performance',
        preferredSport: 'Football',
      );

      expect(plan.weeklySchedule, hasLength(7));
      expect(plan.primaryFocusAreas, ['Agility', 'Endurance']);
      expect(plan.weeklySchedule.first.focusTitle, contains('Agility'));
      expect(plan.weeklySchedule[1].focusTitle, contains('Endurance'));
    },
  );
}
