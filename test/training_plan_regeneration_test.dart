import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:athlete_iq/core/services/auth_service.dart';
import 'package:athlete_iq/core/utils/training_generator.dart';
import 'package:athlete_iq/features/training/training_plan_screen.dart';
import 'package:athlete_iq/models/training_plan.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  Widget buildTestableWidget({
    required AuthService authService,
    required Widget child,
  }) {
    return ChangeNotifierProvider<AuthService>.value(
      value: authService,
      child: MaterialApp(
        home: child,
      ),
    );
  }

  group('Milestone 9 — DailyWorkout & TrainingPlan Serialization', () {
    test('DailyWorkout serializes and deserializes completedDate correctly', () {
      final completionTime = DateTime(2026, 10, 29, 14, 30);
      final workout = DailyWorkout(
        dayName: 'Monday',
        focusTitle: 'Speed Enhancement Focus',
        exercises: [
          ExerciseItem(
            id: 'ex-1',
            name: '30m Sprint',
            description: 'All-out sprint',
            sets: 3,
            repsOrDuration: '3 reps',
            restSeconds: 90,
            difficulty: 'Intermediate',
            categoryAttribute: 'Speed',
            completed: true,
          ),
        ],
        completedDate: completionTime,
      );

      final map = workout.toMap();
      expect(map['completedDate'], completionTime.toIso8601String());

      final restored = DailyWorkout.fromMap(map);
      expect(restored.dayName, 'Monday');
      expect(restored.completedDate, completionTime);
      expect(restored.completedCount, 1);
    });

    test('DailyWorkout handles null/missing completedDate backward-compatibly', () {
      final legacyMap = {
        'dayName': 'Tuesday',
        'focusTitle': 'Agility Drills',
        'exercises': <Map<String, dynamic>>[],
      };

      final workout = DailyWorkout.fromMap(legacyMap);
      expect(workout.dayName, 'Tuesday');
      expect(workout.completedDate, isNull);
    });

    test('DailyWorkout copyWith preserves or updates completedDate', () {
      final workout = DailyWorkout(
        dayName: 'Wednesday',
        focusTitle: 'Recovery',
        exercises: [],
        completedDate: null,
      );

      final now = DateTime.now();
      final updated = workout.copyWith(completedDate: now);
      expect(updated.completedDate, now);

      final unchanged = updated.copyWith(focusTitle: 'Active Recovery');
      expect(unchanged.completedDate, now);
      expect(unchanged.focusTitle, 'Active Recovery');
    });
  });

  group('Milestone 9 — TrainingGenerator Safeguards & Unassessed Attributes', () {
    test('Excludes unassessed 0.0 attributes from being selected as weaknesses', () {
      // Profile has only taken Speed (score 85). Other attributes default to 0.0.
      final plan = TrainingGenerator.generatePlan(
        userId: 'athlete-single-assessment',
        attributeScores: {
          'Speed': 85.0,
          'Agility': 0.0,
          'Reaction': 0.0,
          'Endurance': 0.0,
          'Balance': 0.0,
        },
        fitnessLevel: 'Intermediate',
        athleticGoal: 'Build athletic speed',
        preferredSport: 'Track & Field',
      );

      // Must prioritize verified 'Speed' and not select unassessed 0.0 attributes
      expect(plan.primaryFocusAreas.first, 'Speed');
      // Secondary should be a sensible fallback complementary attribute, not treated as a measured weakness
      expect(plan.primaryFocusAreas.length, 2);
      expect(plan.primaryFocusAreas.contains('Speed'), isTrue);
    });

    test('Defaults to foundational athletic baseline when zero attributes are assessed', () {
      final plan = TrainingGenerator.generatePlan(
        userId: 'athlete-zero-assessment',
        attributeScores: {
          'Speed': 0.0,
          'Agility': 0.0,
          'Reaction': 0.0,
          'Endurance': 0.0,
          'Balance': 0.0,
        },
        fitnessLevel: 'Beginner',
        athleticGoal: 'Get started',
        preferredSport: 'Soccer',
      );

      expect(plan.primaryFocusAreas, ['Agility', 'Speed']);
      expect(plan.weeklySchedule, hasLength(7));
    });

    test('Selects the two lowest verified attributes when multiple are assessed', () {
      final plan = TrainingGenerator.generatePlan(
        userId: 'athlete-multi-assessed',
        attributeScores: {
          'Speed': 92.0,
          'Agility': 65.0,
          'Reaction': 80.0,
          'Endurance': 58.0,
          'Balance': 0.0, // Unassessed
        },
        fitnessLevel: 'Advanced',
        athleticGoal: 'Conditioning',
        preferredSport: 'Basketball',
      );

      // Lowest verified are Endurance (58.0) and Agility (65.0)
      expect(plan.primaryFocusAreas, ['Endurance', 'Agility']);
    });
  });

  group('Milestone 9 — AuthService Demo Mode In-Memory Plan Isolation', () {
    test('demoTrainingPlan is isolated in-memory and resets on session lifecycle', () {
      final auth = AuthService();
      auth.enableExplicitDemoMode();

      expect(auth.isDemoMode, isTrue);
      expect(auth.demoTrainingPlan, isNull);

      final plan = TrainingGenerator.generatePlan(
        userId: auth.effectiveUserId!,
        attributeScores: auth.currentProfile!.attributeScores,
        fitnessLevel: auth.currentProfile!.fitnessLevel,
        athleticGoal: auth.currentProfile!.athleticGoal,
        preferredSport: auth.currentProfile!.preferredSport,
      );

      auth.updateDemoTrainingPlan(plan);
      expect(auth.demoTrainingPlan, isNotNull);
      expect(auth.demoTrainingPlan!.userId, 'demo_athlete_001');

      // Toggling demo mode again clears the plan
      auth.enableExplicitDemoMode();
      expect(auth.demoTrainingPlan, isNull);

      // Re-adding and signing out clears in-memory state
      auth.updateDemoTrainingPlan(plan);
      expect(auth.demoTrainingPlan, isNotNull);
      auth.signOut();
      expect(auth.demoTrainingPlan, isNull);
      expect(auth.isDemoMode, isFalse);
    });
  });

  group('Milestone 9 — TrainingPlanScreen Regeneration UI & Completion Workflow', () {
    testWidgets('Renders Regenerate Plan action buttons in AppBar and completion card', (tester) async {
      final auth = AuthService();
      auth.enableExplicitDemoMode();

      await tester.pumpWidget(
        buildTestableWidget(
          authService: auth,
          child: const TrainingPlanScreen(),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Personalized Training Plan'), findsOneWidget);
      expect(find.byKey(const ValueKey('regenerate_plan_button')), findsOneWidget);
      expect(find.byKey(const ValueKey('regenerate_plan_appbar_button')), findsOneWidget);
    });

    testWidgets('Tapping Regenerate Plan shows confirmation dialog with safe explanation', (tester) async {
      final auth = AuthService();
      auth.enableExplicitDemoMode();

      await tester.pumpWidget(
        buildTestableWidget(
          authService: auth,
          child: const TrainingPlanScreen(),
        ),
      );
      await tester.pumpAndSettle();

      // Tap regenerate button
      await tester.tap(find.byKey(const ValueKey('regenerate_plan_button')));
      await tester.pumpAndSettle();

      // Confirmation dialog is displayed
      expect(find.text('Regenerate 7-Day Plan?'), findsOneWidget);
      expect(
        find.textContaining('starts a fresh weekly cycle and will reset existing workout checkboxes'),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('cancel_regenerate_button')), findsOneWidget);
      expect(find.byKey(const ValueKey('confirm_regenerate_button')), findsOneWidget);

      // Tap Cancel -> dialog dismisses without error
      await tester.tap(find.byKey(const ValueKey('cancel_regenerate_button')));
      await tester.pumpAndSettle();

      expect(find.text('Regenerate 7-Day Plan?'), findsNothing);
      expect(find.text('Personalized Training Plan'), findsOneWidget);
    });

    testWidgets('Confirming regeneration executes recalibration and shows success snackbar', (tester) async {
      final auth = AuthService();
      auth.enableExplicitDemoMode();

      await tester.pumpWidget(
        buildTestableWidget(
          authService: auth,
          child: const TrainingPlanScreen(),
        ),
      );
      await tester.pumpAndSettle();

      // Tap regenerate button
      await tester.tap(find.byKey(const ValueKey('regenerate_plan_button')));
      await tester.pumpAndSettle();

      // Tap confirm button
      await tester.tap(find.byKey(const ValueKey('confirm_regenerate_button')));
      await tester.pumpAndSettle();

      // Success snackbar is shown
      expect(find.byKey(const ValueKey('regenerate_plan_success_snackbar')), findsOneWidget);
      expect(
        find.text('Training plan successfully regenerated and recalibrated.'),
        findsOneWidget,
      );
    });

    testWidgets('Checking all exercises updates workout completedDate and displays badge', (tester) async {
      final auth = AuthService();
      auth.enableExplicitDemoMode();

      await tester.pumpWidget(
        buildTestableWidget(
          authService: auth,
          child: const TrainingPlanScreen(),
        ),
      );
      await tester.pumpAndSettle();

      // Initially no completion badge is shown
      expect(find.byKey(const ValueKey('workout_completed_badge')), findsNothing);

      // Find checkboxes for current day workout exercises
      final checkboxes = find.byType(Checkbox);
      expect(checkboxes, findsWidgets);

      // Check all checkboxes
      for (int i = 0; i < checkboxes.evaluate().length; i++) {
        await tester.tap(checkboxes.at(i));
        await tester.pumpAndSettle();
      }

      // Now the completion badge should be visible
      expect(find.byKey(const ValueKey('workout_completed_badge')), findsOneWidget);
      expect(find.textContaining('Completed on'), findsOneWidget);

      // Unchecking one exercise should remove the badge
      await tester.tap(checkboxes.first);
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('workout_completed_badge')), findsNothing);
    });
  });
}
