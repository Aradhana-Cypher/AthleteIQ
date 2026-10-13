import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../app/theme/app_colors.dart';
import '../../core/services/auth_service.dart';
import '../../core/utils/training_generator.dart';
import '../../models/training_plan.dart';
import '../../shared/widgets/custom_card.dart';

import '../../shared/widgets/custom_button.dart';
import '../drills/drills_library_screen.dart';
import 'workout_runner_screen.dart';

class TrainingPlanScreen extends StatefulWidget {
  const TrainingPlanScreen({super.key});

  @override
  State<TrainingPlanScreen> createState() => _TrainingPlanScreenState();
}

class _TrainingPlanScreenState extends State<TrainingPlanScreen> {
  TrainingPlan? _currentPlan;
  int _selectedDayIndex = 0;

  @override
  void initState() {
    super.initState();
    _loadOrGeneratePlan();
  }

  void _loadOrGeneratePlan() {
    final authService = Provider.of<AuthService>(context, listen: false);
    final profile = authService.currentProfile;

    if (profile != null) {
      final generated = TrainingGenerator.generatePlan(
        userId: profile.id,
        attributeScores: profile.attributeScores,
        fitnessLevel: profile.fitnessLevel,
        athleticGoal: profile.athleticGoal,
        preferredSport: profile.preferredSport,
      );

      setState(() {
        _currentPlan = generated;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_currentPlan == null) {
      return const Center(child: CircularProgressIndicator());
    }

    final schedule = _currentPlan!.weeklySchedule;
    final currentDayWorkout = schedule[_selectedDayIndex];

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('Personalized Training Plan'),
        actions: [
          TextButton.icon(
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => const DrillsLibraryScreen(),
                ),
              );
            },
            icon: const Icon(Icons.sports_rounded, color: AppColors.primary, size: 20),
            label: const Text(
              'Drills',
              style: TextStyle(color: AppColors.primary, fontWeight: FontWeight.bold),
            ),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Weekly Completion Card
              CustomCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text(
                          'WEEKLY TRAINING COMPLETION',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                            letterSpacing: 1.1,
                            color: AppColors.textMuted,
                          ),
                        ),
                        Text(
                          '${_currentPlan!.overallWeeklyCompletion.round()}%',
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                            color: AppColors.primary,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: LinearProgressIndicator(
                        value: _currentPlan!.overallWeeklyCompletion / 100.0,
                        minHeight: 10,
                        backgroundColor: AppColors.surfaceLight,
                        valueColor: const AlwaysStoppedAnimation<Color>(AppColors.primary),
                      ),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 20),

              // Day Horizontal Selector
              SizedBox(
                height: 48,
                child: ListView.builder(
                  scrollDirection: Axis.horizontal,
                  itemCount: schedule.length,
                  itemBuilder: (context, index) {
                    final day = schedule[index];
                    final isSelected = index == _selectedDayIndex;

                    return GestureDetector(
                      onTap: () => setState(() => _selectedDayIndex = index),
                      child: Container(
                        margin: const EdgeInsets.only(right: 8),
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                        decoration: BoxDecoration(
                          color: isSelected ? AppColors.primary : AppColors.surface,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: isSelected ? AppColors.primary : AppColors.surfaceLight,
                          ),
                        ),
                        child: Text(
                          day.dayName.substring(0, 3).toUpperCase(),
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 13,
                            color: isSelected ? Colors.black : AppColors.textSecondary,
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),

              const SizedBox(height: 24),

              // Current Day Header Title
              Row(
                children: [
                  Text(
                    '${currentDayWorkout.dayName} — ',
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  Expanded(
                    child: Text(
                      currentDayWorkout.focusTitle,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        color: AppColors.primary,
                      ),
                    ),
                  ),
                ],
              ),

              const SizedBox(height: 14),

              if (!currentDayWorkout.isRestDay) ...[
                CustomButton(
                  text: currentDayWorkout.completedCount > 0
                      ? 'RESUME WORKOUT RUNNER'
                      : 'START WORKOUT SESSION',
                  icon: Icons.play_arrow_rounded,
                  onPressed: () async {
                    final res = await Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => WorkoutRunnerScreen(
                          workout: currentDayWorkout,
                        ),
                      ),
                    );
                    if (res == true && mounted) {
                      setState(() {});
                    }
                  },
                ),
                const SizedBox(height: 16),
              ],

              if (currentDayWorkout.isRestDay)
                const CustomCard(
                  child: Center(
                    child: Padding(
                      padding: EdgeInsets.all(24.0),
                      child: Column(
                        children: [
                          Icon(Icons.self_improvement_rounded, size: 48, color: AppColors.secondary),
                          SizedBox(height: 12),
                          Text(
                            'Active Recovery Day',
                            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: AppColors.textPrimary),
                          ),
                          SizedBox(height: 4),
                          Text(
                            'Hydrate, stretch, and get adequate rest for peak muscle recovery.',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: AppColors.textSecondary, fontSize: 13),
                          ),
                        ],
                      ),
                    ),
                  ),
                )
              else
                ListView.separated(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: currentDayWorkout.exercises.length,
                  separatorBuilder: (_, i) => const SizedBox(height: 12),
                  itemBuilder: (context, exIndex) {
                    final exercise = currentDayWorkout.exercises[exIndex];

                    return CustomCard(
                      child: Row(
                        children: [
                          Checkbox(
                            value: exercise.completed,
                            activeColor: AppColors.primary,
                            onChanged: (val) {
                              setState(() {
                                exercise.completed = val ?? false;
                              });
                            },
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  exercise.name,
                                  style: TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.bold,
                                    color: exercise.completed
                                        ? AppColors.textMuted
                                        : AppColors.textPrimary,
                                    decoration: exercise.completed
                                        ? TextDecoration.lineThrough
                                        : null,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  exercise.description,
                                  style: const TextStyle(
                                    fontSize: 12,
                                    color: AppColors.textSecondary,
                                  ),
                                ),
                                const SizedBox(height: 8),
                                Row(
                                  children: [
                                    _ExTag(label: '${exercise.sets} sets x ${exercise.repsOrDuration}'),
                                    const SizedBox(width: 8),
                                    _ExTag(label: 'Rest: ${exercise.restSeconds}s'),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ExTag extends StatelessWidget {
  final String label;

  const _ExTag({required this.label});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: AppColors.surfaceLight,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        label,
        style: const TextStyle(fontSize: 11, color: AppColors.textPrimary),
      ),
    );
  }
}
