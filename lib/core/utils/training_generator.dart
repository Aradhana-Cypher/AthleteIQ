import '../../models/training_plan.dart';
import 'package:uuid/uuid.dart';

class TrainingGenerator {
  static final _uuid = const Uuid();

  static TrainingPlan generatePlan({
    required String userId,
    required Map<String, double> attributeScores,
    required String fitnessLevel,
    required String athleticGoal,
    required String preferredSport,
  }) {
    // Filter to only verified positive scores (> 0) to avoid treating unassessed
    // attributes (which default to 0.0) as actual physical weaknesses.
    final verifiedEntries = attributeScores.entries
        .where((e) => e.value > 0)
        .toList()
      ..sort((a, b) => a.value.compareTo(b.value));

    final List<String> weakestAttributes = [];
    if (verifiedEntries.length >= 2) {
      // Pick the two lowest verified assessed attributes
      weakestAttributes.addAll(verifiedEntries.take(2).map((e) => e.key));
    } else if (verifiedEntries.length == 1) {
      // One verified attribute: prioritize it, paired with a foundational complementary attribute
      final singleAttr = verifiedEntries.first.key;
      weakestAttributes.add(singleAttr);
      const fallbackOrder = ['Agility', 'Speed', 'Endurance', 'Reaction', 'Balance'];
      for (final fb in fallbackOrder) {
        if (!weakestAttributes.contains(fb)) {
          weakestAttributes.add(fb);
          break;
        }
      }
    } else {
      // Zero verified assessments completed yet: default to foundational athletic baseline
      weakestAttributes.addAll(['Agility', 'Speed']);
    }

    final List<DailyWorkout> schedule = [];

    final days = [
      'Monday',
      'Tuesday',
      'Wednesday',
      'Thursday',
      'Friday',
      'Saturday',
      'Sunday'
    ];

    int setsMultiplier = fitnessLevel == 'Advanced'
        ? 4
        : fitnessLevel == 'Intermediate'
            ? 3
            : 2;

    for (int i = 0; i < days.length; i++) {
      final day = days[i];

      if (day == 'Wednesday' || day == 'Sunday') {
        // Recovery / Mobility Day
        schedule.add(
          DailyWorkout(
            dayName: day,
            focusTitle: 'Active Recovery & Mobility',
            exercises: [
              ExerciseItem(
                id: _uuid.v4(),
                name: 'Dynamic Foam Rolling',
                description: 'Target quads, hamstrings, and calves',
                sets: 2,
                repsOrDuration: '60 sec per muscle',
                restSeconds: 30,
                difficulty: 'All Levels',
                categoryAttribute: 'Recovery',
              ),
              ExerciseItem(
                id: _uuid.v4(),
                name: 'Hip & Ankle Mobility Flow',
                description: 'Deep squat hold & thoracic rotations',
                sets: 3,
                repsOrDuration: '10 reps each',
                restSeconds: 45,
                difficulty: 'All Levels',
                categoryAttribute: 'Balance',
              ),
            ],
          ),
        );
      } else if (day == 'Monday' || day == 'Thursday') {
        // Primary Weakness Focus Day
        final targetAttr = weakestAttributes[0];
        schedule.add(
          DailyWorkout(
            dayName: day,
            focusTitle: '$targetAttr Enhancement Focus',
            exercises: _getExercisesForAttribute(
                targetAttr, setsMultiplier, fitnessLevel),
          ),
        );
      } else if (day == 'Tuesday' || day == 'Friday') {
        // Secondary Weakness / Sport Specific Focus Day
        final targetAttr = weakestAttributes.length > 1
            ? weakestAttributes[1]
            : 'Speed';
        schedule.add(
          DailyWorkout(
            dayName: day,
            focusTitle: '$targetAttr & $preferredSport Conditioning',
            exercises: _getExercisesForAttribute(
                targetAttr, setsMultiplier, fitnessLevel),
          ),
        );
      } else {
        // Saturday Athletic Explosiveness
        schedule.add(
          DailyWorkout(
            dayName: day,
            focusTitle: 'Full-Body Athletic Power',
            exercises: [
              ExerciseItem(
                id: _uuid.v4(),
                name: 'Plyometric Box Jumps',
                description: 'Explosive vertical jump to box',
                sets: setsMultiplier,
                repsOrDuration: '6 reps',
                restSeconds: 90,
                difficulty: fitnessLevel,
                categoryAttribute: 'Speed',
              ),
              ExerciseItem(
                id: _uuid.v4(),
                name: 'Medicine Ball Chest Pass Sprints',
                description: 'Explosive pass followed by 10m sprint',
                sets: setsMultiplier,
                repsOrDuration: '5 rounds',
                restSeconds: 75,
                difficulty: fitnessLevel,
                categoryAttribute: 'Agility',
              ),
            ],
          ),
        );
      }
    }

    return TrainingPlan(
      id: _uuid.v4(),
      userId: userId,
      generatedDate: DateTime.now(),
      primaryFocusAreas: weakestAttributes,
      weeklySchedule: schedule,
    );
  }

  static List<ExerciseItem> _getExercisesForAttribute(
      String attribute, int sets, String fitnessLevel) {
    switch (attribute.toLowerCase()) {
      case 'agility':
        return [
          ExerciseItem(
            id: _uuid.v4(),
            name: '5-10-5 Pro Agility Shuttle',
            description: 'Sprint 5 yards right, touch line, 10 yards left, 5 yards finish',
            sets: sets,
            repsOrDuration: '4 reps',
            restSeconds: 60,
            difficulty: fitnessLevel,
            categoryAttribute: 'Agility',
          ),
          ExerciseItem(
            id: _uuid.v4(),
            name: 'Speed Ladder I-Out Quick Steps',
            description: 'Fast footwork through 10-rung agility ladder',
            sets: sets + 1,
            repsOrDuration: '30 seconds',
            restSeconds: 45,
            difficulty: fitnessLevel,
            categoryAttribute: 'Agility',
          ),
          ExerciseItem(
            id: _uuid.v4(),
            name: 'Cone Crossover Drills',
            description: 'Lateral shuffle and quick direction cuts around 4 cones',
            sets: sets,
            repsOrDuration: '5 rounds',
            restSeconds: 60,
            difficulty: fitnessLevel,
            categoryAttribute: 'Agility',
          ),
        ];

      case 'speed':
        return [
          ExerciseItem(
            id: _uuid.v4(),
            name: 'Max Velocity Sprint Acceleration',
            description: 'Full exertion 30m sprint from standing start',
            sets: sets,
            repsOrDuration: '4 x 30m',
            restSeconds: 90,
            difficulty: fitnessLevel,
            categoryAttribute: 'Speed',
          ),
          ExerciseItem(
            id: _uuid.v4(),
            name: 'Resisted Band High Knees',
            description: 'Drive knees rhythmically against resistance band',
            sets: sets,
            repsOrDuration: '20 seconds',
            restSeconds: 60,
            difficulty: fitnessLevel,
            categoryAttribute: 'Speed',
          ),
          ExerciseItem(
            id: _uuid.v4(),
            name: 'Bounding & Broad Jumps',
            description: 'Explosive horizontal stride bounds for force production',
            sets: sets,
            repsOrDuration: '6 bounds',
            restSeconds: 75,
            difficulty: fitnessLevel,
            categoryAttribute: 'Speed',
          ),
        ];

      case 'reaction':
        return [
          ExerciseItem(
            id: _uuid.v4(),
            name: 'Visual Signal Directional Reaction',
            description: 'Sprint in direction of visual cue upon stimulus trigger',
            sets: sets,
            repsOrDuration: '8 signals',
            restSeconds: 45,
            difficulty: fitnessLevel,
            categoryAttribute: 'Reaction',
          ),
          ExerciseItem(
            id: _uuid.v4(),
            name: 'Tennis Ball Wall Catch Drills',
            description: 'Stand 2m from wall, throw and catch rapid bounces',
            sets: sets + 1,
            repsOrDuration: '45 seconds',
            restSeconds: 30,
            difficulty: fitnessLevel,
            categoryAttribute: 'Reaction',
          ),
        ];

      case 'endurance':
        return [
          ExerciseItem(
            id: _uuid.v4(),
            name: 'HIIT Aerobic Shuttle Intervals',
            description: '15 sec max effort shuttle sprint, 15 sec rest walking',
            sets: sets + 2,
            repsOrDuration: '8 intervals',
            restSeconds: 15,
            difficulty: fitnessLevel,
            categoryAttribute: 'Endurance',
          ),
          ExerciseItem(
            id: _uuid.v4(),
            name: 'Tempo Running Circuit',
            description: '70% max effort sustained cardio lap run',
            sets: sets,
            repsOrDuration: '3 minutes',
            restSeconds: 60,
            difficulty: fitnessLevel,
            categoryAttribute: 'Endurance',
          ),
        ];

      case 'balance':
        return [
          ExerciseItem(
            id: _uuid.v4(),
            name: 'Single-Leg Proprioceptive Stance',
            description: 'Single leg stance on unstable surface with closed eyes',
            sets: sets,
            repsOrDuration: '45 sec each leg',
            restSeconds: 30,
            difficulty: fitnessLevel,
            categoryAttribute: 'Balance',
          ),
          ExerciseItem(
            id: _uuid.v4(),
            name: 'Star Excursion Reach Drill',
            description: 'Balance on one leg while reaching opposite leg 8 directions',
            sets: sets,
            repsOrDuration: '3 rounds per leg',
            restSeconds: 45,
            difficulty: fitnessLevel,
            categoryAttribute: 'Balance',
          ),
        ];

      default:
        return [
          ExerciseItem(
            id: _uuid.v4(),
            name: 'General Athletic Conditioning',
            description: 'Full body movement blend',
            sets: sets,
            repsOrDuration: '10 reps',
            restSeconds: 60,
            difficulty: fitnessLevel,
            categoryAttribute: attribute,
          ),
        ];
    }
  }
}
