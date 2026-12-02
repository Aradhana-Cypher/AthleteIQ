import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../app/theme/app_colors.dart';
import '../../core/services/auth_service.dart';
import '../../core/services/firestore_service.dart';
import '../../core/utils/training_generator.dart';
import '../../models/assessment_result.dart';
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
  bool _isLoading = true;
  String? _loadError;
  bool _isRegenerating = false;

  @override
  void initState() {
    super.initState();
    _loadOrGeneratePlan();
  }

  Future<void> _loadOrGeneratePlan() async {
    final authService = Provider.of<AuthService>(context, listen: false);
    final effectiveUid = authService.effectiveUserId;
    final profile = authService.currentProfile;

    if (effectiveUid == null || effectiveUid.isEmpty) {
      if (mounted) {
        setState(() {
          _isLoading = false;
          _loadError = 'Please sign in or enter Demo Mode to view training plans.';
        });
      }
      return;
    }

    if (profile == null) {
      if (mounted) {
        setState(() {
          _isLoading = false;
          _loadError = 'Your athlete profile is unavailable. Please complete setup first.';
        });
      }
      return;
    }

    try {
      TrainingPlan? plan;
      final canPersist =
          authService.isConfigured &&
          authService.firebaseUser != null &&
          !authService.isDemoMode;
      var isNewPlan = false;
      if (canPersist) {
        plan = await FirestoreService().getLatestTrainingPlan(effectiveUid);
      } else if (authService.isDemoMode) {
        plan = authService.demoTrainingPlan;
      }

      if (plan == null) {
        isNewPlan = true;
        plan = TrainingGenerator.generatePlan(
          userId: effectiveUid,
          attributeScores: profile.attributeScores,
          fitnessLevel: profile.fitnessLevel,
          athleticGoal: profile.athleticGoal,
          preferredSport: profile.preferredSport,
        );
      }

      if (!mounted) return;
      // Guard against race conditions during account transitions
      if (Provider.of<AuthService>(context, listen: false).effectiveUserId != effectiveUid) {
        return;
      }

      if (canPersist && isNewPlan) {
        await FirestoreService().saveTrainingPlan(plan);
      } else if (authService.isDemoMode && isNewPlan) {
        authService.updateDemoTrainingPlan(plan);
      }

      if (mounted) {
        setState(() {
          _currentPlan = plan;
          _isLoading = false;
          _loadError = null;
        });
      }
    } catch (_) {
      if (mounted) {
        // Discard stale error if account switched
        if (Provider.of<AuthService>(context, listen: false).effectiveUserId != effectiveUid) {
          return;
        }
        setState(() {
          _currentPlan = TrainingGenerator.generatePlan(
            userId: effectiveUid,
            attributeScores: profile.attributeScores,
            fitnessLevel: profile.fitnessLevel,
            athleticGoal: profile.athleticGoal,
            preferredSport: profile.preferredSport,
          );
          _isLoading = false;
          _loadError =
              'Could not sync your saved plan. Changes will remain local for now.';
        });
      }
    }
  }

  Future<void> _savePlan() async {
    final authService = Provider.of<AuthService>(context, listen: false);
    final effectiveUid = authService.effectiveUserId;
    final plan = _currentPlan;
    if (plan == null || effectiveUid == null) return;

    if (authService.isDemoMode) {
      authService.updateDemoTrainingPlan(plan);
      return;
    }

    if (!authService.isConfigured || authService.firebaseUser == null) {
      return;
    }

    try {
      final scopedPlan =
          plan.userId == effectiveUid ? plan : plan.copyWith(userId: effectiveUid);
      await FirestoreService().saveTrainingPlan(scopedPlan);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Could not save workout progress. Please try again.'),
          ),
        );
      }
    }
  }

  Future<void> _confirmAndRegeneratePlan() async {
    if (_isRegenerating) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.surface,
        title: const Text(
          'Regenerate 7-Day Plan?',
          style: TextStyle(
            color: AppColors.textPrimary,
            fontWeight: FontWeight.bold,
          ),
        ),
        content: const Text(
          'This will recalibrate your weekly training schedule based on your latest verified assessment scores and current fitness level.\n\nNote: This starts a fresh weekly cycle and will reset existing workout checkboxes for this week. Your historical assessment results and overall stats will remain safe.',
          style: TextStyle(
            color: AppColors.textSecondary,
            fontSize: 14,
          ),
        ),
        actions: [
          TextButton(
            key: const ValueKey('cancel_regenerate_button'),
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            key: const ValueKey('confirm_regenerate_button'),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primary,
              foregroundColor: Colors.black,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Regenerate Plan'),
          ),
        ],
      ),
    );

    if (confirmed == true && mounted) {
      await _executePlanRegeneration();
    }
  }

  Future<void> _executePlanRegeneration() async {
    if (_isRegenerating) return;

    final authService = Provider.of<AuthService>(context, listen: false);
    final effectiveUid = authService.effectiveUserId;
    final profile = authService.currentProfile;

    if (effectiveUid == null || effectiveUid.isEmpty || profile == null) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Cannot regenerate plan: No active athlete profile found.'),
            backgroundColor: AppColors.danger,
          ),
        );
      }
      return;
    }

    setState(() {
      _isRegenerating = true;
    });

    try {
      // 1. Gather latest verified positive assessment scores
      final verifiedScores = <String, double>{};
      for (final entry in profile.attributeScores.entries) {
        if (entry.value > 0) {
          verifiedScores[entry.key] = entry.value;
        }
      }

      // Incorporate latest assessment history if available
      List<AssessmentResult> history = [];
      if (authService.isDemoMode) {
        history = authService.demoAssessmentHistory;
      } else if (authService.isConfigured && authService.firebaseUser != null) {
        try {
          history = await FirestoreService()
              .getAssessmentHistory(effectiveUid)
              .first
              .timeout(const Duration(seconds: 5));
        } catch (_) {
          // If Firestore history stream times out, continue with current profile scores
        }
      }

      // Sort history chronologically newest first to strictly capture the latest eligible result
      final sortedHistory = List<AssessmentResult>.from(history)
        ..sort((a, b) => b.timestamp.compareTo(a.timestamp));
      final Map<String, double> latestHistoryScores = {};
      for (final res in sortedHistory) {
        if (res.isEligibleForOfficialAnalytics &&
            !latestHistoryScores.containsKey(res.type)) {
          latestHistoryScores[res.type] = res.normalizedScore;
        }
      }
      for (final entry in latestHistoryScores.entries) {
        verifiedScores[entry.key] = entry.value;
      }

      // 2. Generate calibrated plan
      final newPlan = TrainingGenerator.generatePlan(
        userId: effectiveUid,
        attributeScores: verifiedScores,
        fitnessLevel: profile.fitnessLevel,
        athleticGoal: profile.athleticGoal,
        preferredSport: profile.preferredSport,
      );

      // Guard against race condition if user signed out or switched account during async
      if (!mounted) return;
      if (Provider.of<AuthService>(context, listen: false).effectiveUserId != effectiveUid) {
        return;
      }

      // 3. Persist new plan
      if (authService.isDemoMode) {
        authService.updateDemoTrainingPlan(newPlan);
      } else if (authService.isConfigured && authService.firebaseUser != null) {
        await FirestoreService().saveTrainingPlan(newPlan);
      }

      // 4. Update UI state on successful generation and persistence
      if (mounted) {
        setState(() {
          _currentPlan = newPlan;
          _selectedDayIndex = 0;
          _isRegenerating = false;
        });

        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            key: ValueKey('regenerate_plan_success_snackbar'),
            content: Text('Training plan successfully regenerated and recalibrated.'),
            backgroundColor: AppColors.secondary,
          ),
        );
      }
    } catch (_) {
      // 5. Rollback / Safety: Keep existing plan intact on failure
      if (mounted) {
        setState(() {
          _isRegenerating = false;
        });

        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            key: ValueKey('regenerate_plan_error_snackbar'),
            content: Text('Could not regenerate plan. Your existing plan has been preserved.'),
            backgroundColor: AppColors.danger,
          ),
        );
      }
    }
  }

  static String _formatDate(DateTime dt) {
    const months = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'
    ];
    final m = months[dt.month - 1];
    final h = dt.hour % 12 == 0 ? 12 : dt.hour % 12;
    final ampm = dt.hour >= 12 ? 'PM' : 'AM';
    final min = dt.minute.toString().padLeft(2, '0');
    return '$m ${dt.day}, ${dt.year} • $h:$min $ampm';
  }

  @override
  Widget build(BuildContext context) {
    final authService = Provider.of<AuthService>(context);
    // If account switched while in memory, re-sync to prevent stale account plan display
    if (_currentPlan != null &&
        authService.effectiveUserId != null &&
        _currentPlan!.userId != authService.effectiveUserId) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _loadOrGeneratePlan();
      });
    }

    if (_isLoading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_currentPlan == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            _loadError ?? 'A training plan could not be created.',
            textAlign: TextAlign.center,
            style: const TextStyle(color: AppColors.textSecondary),
          ),
        ),
      );
    }

    final schedule = _currentPlan!.weeklySchedule;
    final currentDayWorkout = schedule[_selectedDayIndex];

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('Personalized Training Plan'),
        actions: [
          IconButton(
            key: const ValueKey('regenerate_plan_appbar_button'),
            tooltip: 'Regenerate Plan',
            icon: _isRegenerating
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(
                    Icons.restart_alt_rounded,
                    color: AppColors.textPrimary,
                  ),
            onPressed: _isRegenerating ? null : _confirmAndRegeneratePlan,
          ),
          TextButton.icon(
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const DrillsLibraryScreen()),
              );
            },
            icon: const Icon(
              Icons.sports_rounded,
              color: AppColors.primary,
              size: 20,
            ),
            label: const Text(
              'Drills',
              style: TextStyle(
                color: AppColors.primary,
                fontWeight: FontWeight.bold,
              ),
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
              if (_loadError != null) ...[
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppColors.accentGold.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    _loadError!,
                    style: const TextStyle(
                      color: AppColors.accentGold,
                      fontSize: 12,
                    ),
                  ),
                ),
                const SizedBox(height: 16),
              ],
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
                        valueColor: const AlwaysStoppedAnimation<Color>(
                          AppColors.primary,
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        key: const ValueKey('regenerate_plan_button'),
                        onPressed: _isRegenerating ? null : _confirmAndRegeneratePlan,
                        icon: _isRegenerating
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              )
                            : const Icon(Icons.refresh_rounded, size: 18),
                        label: Text(
                          _isRegenerating
                              ? 'Recalibrating Plan...'
                              : 'Regenerate Plan',
                        ),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: AppColors.primary,
                          side: const BorderSide(color: AppColors.primary),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8),
                          ),
                        ),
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
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 12,
                        ),
                        decoration: BoxDecoration(
                          color: isSelected
                              ? AppColors.primary
                              : AppColors.surface,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: isSelected
                                ? AppColors.primary
                                : AppColors.surfaceLight,
                          ),
                        ),
                        child: Text(
                          day.dayName.substring(0, 3).toUpperCase(),
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 13,
                            color: isSelected
                                ? Colors.black
                                : AppColors.textSecondary,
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
              if (currentDayWorkout.completedDate != null) ...[
                const SizedBox(height: 6),
                Container(
                  key: const ValueKey('workout_completed_badge'),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.primary.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(
                      color: AppColors.primary.withValues(alpha: 0.4),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.check_circle_rounded,
                        size: 14,
                        color: AppColors.primary,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        'Completed on ${_formatDate(currentDayWorkout.completedDate!)}',
                        style: const TextStyle(
                          color: AppColors.primary,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ],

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
                        builder: (_) =>
                            WorkoutRunnerScreen(workout: currentDayWorkout),
                      ),
                    );
                    if (res == true && mounted) {
                      setState(() {});
                      await _savePlan();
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
                          Icon(
                            Icons.self_improvement_rounded,
                            size: 48,
                            color: AppColors.secondary,
                          ),
                          SizedBox(height: 12),
                          Text(
                            'Active Recovery Day',
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                              color: AppColors.textPrimary,
                            ),
                          ),
                          SizedBox(height: 4),
                          Text(
                            'Hydrate, stretch, and get adequate rest for peak muscle recovery.',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: AppColors.textSecondary,
                              fontSize: 13,
                            ),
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
                                if (currentDayWorkout.totalCount > 0 &&
                                    currentDayWorkout.completedCount ==
                                        currentDayWorkout.totalCount) {
                                  currentDayWorkout.completedDate ??=
                                      DateTime.now();
                                } else if (currentDayWorkout.completedCount <
                                    currentDayWorkout.totalCount) {
                                  currentDayWorkout.completedDate = null;
                                }
                              });
                              _savePlan();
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
                                    _ExTag(
                                      label:
                                          '${exercise.sets} sets x ${exercise.repsOrDuration}',
                                    ),
                                    const SizedBox(width: 8),
                                    _ExTag(
                                      label: 'Rest: ${exercise.restSeconds}s',
                                    ),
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
