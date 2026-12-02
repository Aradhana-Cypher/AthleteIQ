import 'dart:async';
import 'package:flutter/material.dart';
import '../../app/theme/app_colors.dart';
import '../../models/training_plan.dart';
import '../../shared/widgets/custom_button.dart';
import '../../shared/widgets/custom_card.dart';

enum WorkoutRunnerState {
  activeExercise,
  restTimer,
  workoutComplete,
}

class WorkoutRunnerScreen extends StatefulWidget {
  final DailyWorkout workout;

  const WorkoutRunnerScreen({
    super.key,
    required this.workout,
  });

  @override
  State<WorkoutRunnerScreen> createState() => _WorkoutRunnerScreenState();
}

class _WorkoutRunnerScreenState extends State<WorkoutRunnerScreen> {
  WorkoutRunnerState _currentState = WorkoutRunnerState.activeExercise;

  int _currentExerciseIndex = 0;
  int _currentSetIndex = 1;

  // Timers
  Timer? _activeTimer;
  bool _isPaused = false;

  int _exerciseElapsedSeconds = 0;
  int _totalWorkoutElapsedSeconds = 0;
  int _restSecondsRemaining = 0;

  @override
  void initState() {
    super.initState();
    _startExerciseTimer();
    _startTotalWorkoutTimer();
  }

  @override
  void dispose() {
    _activeTimer?.cancel();
    super.dispose();
  }

  void _startTotalWorkoutTimer() {
    Timer.periodic(const Duration(seconds: 1), (t) {
      if (mounted) {
        setState(() {
          _totalWorkoutElapsedSeconds++;
        });
      } else {
        t.cancel();
      }
    });
  }

  void _startExerciseTimer() {
    _activeTimer?.cancel();
    _exerciseElapsedSeconds = 0;
    _isPaused = false;

    _activeTimer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (mounted && !_isPaused && _currentState == WorkoutRunnerState.activeExercise) {
        setState(() {
          _exerciseElapsedSeconds++;
        });
      }
    });
  }

  void _startRestTimer(int restSeconds) {
    _activeTimer?.cancel();
    _restSecondsRemaining = restSeconds > 0 ? restSeconds : 30;
    _currentState = WorkoutRunnerState.restTimer;
    _isPaused = false;

    _activeTimer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (mounted && !_isPaused) {
        if (_restSecondsRemaining > 1) {
          setState(() {
            _restSecondsRemaining--;
          });
        } else {
          t.cancel();
          _advanceAfterRest();
        }
      }
    });
  }

  void _togglePause() {
    setState(() {
      _isPaused = !_isPaused;
    });
  }

  void _completeCurrentSetOrExercise() {
    final currentExercise = widget.workout.exercises[_currentExerciseIndex];

    if (_currentSetIndex < currentExercise.sets) {
      // More sets remain for current exercise
      setState(() {
        _currentSetIndex++;
      });
      _startRestTimer(currentExercise.restSeconds);
    } else {
      // Current exercise fully completed
      currentExercise.completed = true;

      if (_currentExerciseIndex < widget.workout.exercises.length - 1) {
        // Move to next exercise after rest
        _startRestTimer(currentExercise.restSeconds);
      } else {
        // Entire workout finished!
        _finishWorkout();
      }
    }
  }

  void _advanceAfterRest() {
    final currentExercise = widget.workout.exercises[_currentExerciseIndex];

    if (currentExercise.completed && _currentExerciseIndex < widget.workout.exercises.length - 1) {
      setState(() {
        _currentExerciseIndex++;
        _currentSetIndex = 1;
        _currentState = WorkoutRunnerState.activeExercise;
      });
      _startExerciseTimer();
    } else {
      setState(() {
        _currentState = WorkoutRunnerState.activeExercise;
      });
      _startExerciseTimer();
    }
  }

  void _skipRest() {
    _activeTimer?.cancel();
    _advanceAfterRest();
  }

  void _addRestTime(int additionalSeconds) {
    setState(() {
      _restSecondsRemaining += additionalSeconds;
    });
  }

  void _goToPreviousExercise() {
    if (_currentSetIndex > 1) {
      setState(() {
        _currentSetIndex--;
        _currentState = WorkoutRunnerState.activeExercise;
      });
      _startExerciseTimer();
    } else if (_currentExerciseIndex > 0) {
      setState(() {
        _currentExerciseIndex--;
        final prevEx = widget.workout.exercises[_currentExerciseIndex];
        _currentSetIndex = prevEx.sets;
        _currentState = WorkoutRunnerState.activeExercise;
      });
      _startExerciseTimer();
    }
  }

  void _finishWorkout() {
    _activeTimer?.cancel();
    // Mark all remaining exercises in this workout as completed
    for (final ex in widget.workout.exercises) {
      ex.completed = true;
    }
    widget.workout.completedDate = DateTime.now();

    setState(() {
      _currentState = WorkoutRunnerState.workoutComplete;
    });
  }

  String _formatTime(int totalSeconds) {
    final mins = totalSeconds ~/ 60;
    final secs = totalSeconds % 60;
    return '${mins.toString().padLeft(2, '0')}:${secs.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: Text('${widget.workout.dayName} Workout Runner'),
        leading: IconButton(
          icon: const Icon(Icons.close_rounded),
          onPressed: () => _confirmExit(context),
        ),
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 600),
            child: Padding(
              padding: const EdgeInsets.all(20.0),
              child: _buildBodyContent(),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildBodyContent() {
    switch (_currentState) {
      case WorkoutRunnerState.activeExercise:
        return _buildActiveExerciseView();
      case WorkoutRunnerState.restTimer:
        return _buildRestTimerView();
      case WorkoutRunnerState.workoutComplete:
        return _buildWorkoutCompleteView();
    }
  }

  Widget _buildActiveExerciseView() {
    final exercises = widget.workout.exercises;
    if (exercises.isEmpty) {
      return const Center(child: Text('No exercises found in workout.'));
    }

    final currentEx = exercises[_currentExerciseIndex];
    final progressVal = (_currentExerciseIndex + 1) / exercises.length;

    return Column(
      children: [
        // Overall Progress Bar & Workout Timer
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'EXERCISE ${_currentExerciseIndex + 1} OF ${exercises.length}',
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                      letterSpacing: 1.1,
                      color: AppColors.textMuted,
                    ),
                  ),
                  const SizedBox(height: 6),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(
                      value: progressVal,
                      minHeight: 8,
                      backgroundColor: AppColors.surfaceLight,
                      valueColor: const AlwaysStoppedAnimation<Color>(AppColors.primary),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 16),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: AppColors.surfaceLight,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                children: [
                  const Icon(Icons.timer_outlined, size: 14, color: AppColors.primary),
                  const SizedBox(width: 4),
                  Text(
                    _formatTime(_totalWorkoutElapsedSeconds),
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      color: AppColors.textPrimary,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),

        const SizedBox(height: 24),

        // Main Exercise Card
        Expanded(
          child: CustomCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Category & Difficulty Tags
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: AppColors.primary.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(color: AppColors.primary.withValues(alpha: 0.4)),
                      ),
                      child: Text(
                        currentEx.categoryAttribute.toUpperCase(),
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          color: AppColors.primary,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: AppColors.surfaceLight,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        currentEx.difficulty,
                        style: const TextStyle(
                          fontSize: 11,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ),
                    const Spacer(),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: AppColors.accentGold.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        'SET $_currentSetIndex / ${currentEx.sets}',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          color: AppColors.accentGold,
                        ),
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 16),

                // Exercise Title
                Text(
                  currentEx.name,
                  style: const TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.bold,
                    color: AppColors.textPrimary,
                  ),
                ),

                const SizedBox(height: 6),

                // Exercise Description
                Text(
                  currentEx.description,
                  style: const TextStyle(
                    fontSize: 14,
                    color: AppColors.textSecondary,
                    height: 1.4,
                  ),
                ),

                const SizedBox(height: 16),

                // Target Reps / Duration Banner
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceLight,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.fitness_center_rounded, color: AppColors.primary, size: 20),
                      const SizedBox(width: 10),
                      const Text(
                        'Target Goal: ',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.bold,
                          color: AppColors.textSecondary,
                        ),
                      ),
                      Text(
                        currentEx.repsOrDuration,
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.bold,
                          color: AppColors.primary,
                        ),
                      ),
                    ],
                  ),
                ),

                const Spacer(),

                // Timer Display Center
                Center(
                  child: Column(
                    children: [
                      Text(
                        _formatTime(_exerciseElapsedSeconds),
                        style: const TextStyle(
                          fontSize: 64,
                          fontWeight: FontWeight.w900,
                          color: AppColors.textPrimary,
                          letterSpacing: -1,
                        ),
                      ),
                      const Text(
                        'EXERCISE TIME',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          letterSpacing: 1.5,
                          color: AppColors.textMuted,
                        ),
                      ),
                    ],
                  ),
                ),

                const Spacer(),
              ],
            ),
          ),
        ),

        const SizedBox(height: 16),

        // Controls Row: Previous, Pause/Resume, Next Set
        Row(
          children: [
            // Previous Button
            IconButton.filledTonal(
              icon: const Icon(Icons.skip_previous_rounded),
              style: IconButton.styleFrom(
                backgroundColor: AppColors.surfaceLight,
                foregroundColor: AppColors.textPrimary,
                padding: const EdgeInsets.all(16),
              ),
              onPressed: (_currentExerciseIndex > 0 || _currentSetIndex > 1)
                  ? _goToPreviousExercise
                  : null,
            ),
            const SizedBox(width: 12),

            // Pause / Resume Toggle
            IconButton.filledTonal(
              icon: Icon(_isPaused ? Icons.play_arrow_rounded : Icons.pause_rounded),
              style: IconButton.styleFrom(
                backgroundColor: AppColors.secondary.withValues(alpha: 0.2),
                foregroundColor: AppColors.secondary,
                padding: const EdgeInsets.all(16),
              ),
              onPressed: _togglePause,
            ),
            const SizedBox(width: 12),

            // Complete Set / Next Exercise Button
            Expanded(
              child: CustomButton(
                text: _currentSetIndex < currentEx.sets
                    ? 'COMPLETE SET $_currentSetIndex'
                    : (_currentExerciseIndex < exercises.length - 1
                        ? 'NEXT EXERCISE'
                        : 'FINISH WORKOUT'),
                icon: Icons.check_circle_rounded,
                onPressed: _completeCurrentSetOrExercise,
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildRestTimerView() {
    final exercises = widget.workout.exercises;
    final nextExercise = _currentExerciseIndex < exercises.length - 1
        ? exercises[_currentExerciseIndex + (widget.workout.exercises[_currentExerciseIndex].completed ? 1 : 0)]
        : exercises[_currentExerciseIndex];

    return Column(
      children: [
        const SizedBox(height: 20),
        const Icon(Icons.self_improvement_rounded, size: 56, color: AppColors.secondary),
        const SizedBox(height: 12),
        const Text(
          'REST & RECOVER',
          style: TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.w900,
            letterSpacing: 1.5,
            color: AppColors.textPrimary,
          ),
        ),
        const SizedBox(height: 4),
        const Text(
          'Breathe deeply and prepare for your next set',
          style: TextStyle(fontSize: 13, color: AppColors.textSecondary),
        ),

        const SizedBox(height: 32),

        // Giant Rest Countdown
        Center(
          child: Column(
            children: [
              Text(
                '$_restSecondsRemaining',
                style: const TextStyle(
                  fontSize: 100,
                  fontWeight: FontWeight.w900,
                  color: AppColors.secondary,
                  letterSpacing: -2,
                ),
              ),
              const Text(
                'SECONDS REMAINING',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                  letterSpacing: 1.5,
                  color: AppColors.textMuted,
                ),
              ),
            ],
          ),
        ),

        const SizedBox(height: 32),

        // Next Up Card
        CustomCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'NEXT UP',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.bold,
                  letterSpacing: 1.1,
                  color: AppColors.primary,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                nextExercise.name,
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                '${nextExercise.sets} sets x ${nextExercise.repsOrDuration}',
                style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
              ),
            ],
          ),
        ),

        const Spacer(),

        // Rest Controls: +10s & Skip Rest
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                icon: const Icon(Icons.add_rounded, size: 18),
                label: const Text('+10 SEC REST'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.textPrimary,
                  side: const BorderSide(color: AppColors.surfaceLight),
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                onPressed: () => _addRestTime(10),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: CustomButton(
                text: 'SKIP REST',
                icon: Icons.play_arrow_rounded,
                backgroundColor: AppColors.primary,
                textColor: Colors.black,
                onPressed: _skipRest,
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildWorkoutCompleteView() {
    final totalExercises = widget.workout.exercises.length;

    return SingleChildScrollView(
      child: Column(
        children: [
          const SizedBox(height: 24),

          // Completion Trophy Icon
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: AppColors.primary.withValues(alpha: 0.15),
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.emoji_events_rounded,
              color: AppColors.primary,
              size: 64,
            ),
          ),

          const SizedBox(height: 16),

          const Text(
            'Workout Completed!',
            style: TextStyle(
              fontSize: 26,
              fontWeight: FontWeight.w900,
              color: AppColors.textPrimary,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Great job executing your ${widget.workout.focusTitle} training session.',
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 14,
              color: AppColors.textSecondary,
            ),
          ),

          const SizedBox(height: 24),

          // Summary Stats Card
          CustomCard(
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: [
                _buildStatItem(
                  icon: Icons.fitness_center_rounded,
                  value: '$totalExercises',
                  label: 'Exercises Completed',
                  color: AppColors.primary,
                ),
                Container(width: 1, height: 40, color: AppColors.surfaceLight),
                _buildStatItem(
                  icon: Icons.timer_rounded,
                  value: _formatTime(_totalWorkoutElapsedSeconds),
                  label: 'Total Duration',
                  color: AppColors.secondary,
                ),
              ],
            ),
          ),

          const SizedBox(height: 20),

          // Completed Exercises List
          CustomCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'COMPLETED DRILLS SUMMARY',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    letterSpacing: 1.1,
                    color: AppColors.textMuted,
                  ),
                ),
                const SizedBox(height: 12),
                ListView.separated(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: widget.workout.exercises.length,
                  separatorBuilder: (_, i) => const Divider(color: AppColors.surfaceLight),
                  itemBuilder: (context, i) {
                    final ex = widget.workout.exercises[i];
                    return Row(
                      children: [
                        const Icon(Icons.check_circle_rounded, color: AppColors.primary, size: 20),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            ex.name,
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.bold,
                              color: AppColors.textPrimary,
                            ),
                          ),
                        ),
                        Text(
                          '${ex.sets} sets',
                          style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
                        ),
                      ],
                    );
                  },
                ),
              ],
            ),
          ),

          const SizedBox(height: 24),

          CustomButton(
            text: 'RETURN TO TRAINING PLAN',
            icon: Icons.arrow_back_rounded,
            onPressed: () => Navigator.of(context).pop(true),
          ),
        ],
      ),
    );
  }

  Widget _buildStatItem({
    required IconData icon,
    required String value,
    required String label,
    required Color color,
  }) {
    return Column(
      children: [
        Icon(icon, color: color, size: 24),
        const SizedBox(height: 6),
        Text(
          value,
          style: TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.bold,
            color: color,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          label,
          style: const TextStyle(
            fontSize: 11,
            color: AppColors.textMuted,
          ),
        ),
      ],
    );
  }

  void _confirmExit(BuildContext context) {
    if (_currentState == WorkoutRunnerState.workoutComplete) {
      Navigator.of(context).pop(true);
      return;
    }

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.surface,
        title: const Text('Exit Workout Runner?', style: TextStyle(color: AppColors.textPrimary)),
        content: const Text(
          'Your active workout timer will be stopped. Are you sure you want to exit?',
          style: TextStyle(color: AppColors.textSecondary),
        ),
        actions: [
          TextButton(
            child: const Text('CANCEL', style: TextStyle(color: AppColors.textMuted)),
            onPressed: () => Navigator.of(ctx).pop(),
          ),
          TextButton(
            child: const Text('EXIT WORKOUT', style: TextStyle(color: AppColors.danger)),
            onPressed: () {
              Navigator.of(ctx).pop();
              Navigator.of(context).pop(false);
            },
          ),
        ],
      ),
    );
  }
}
