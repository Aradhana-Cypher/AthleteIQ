import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../app/theme/app_colors.dart';
import '../../core/services/auth_service.dart';
import '../../core/services/feedback_service.dart';
import '../../core/services/firestore_service.dart';
import '../../core/utils/scoring_engine.dart';
import '../../models/assessment_result.dart';
import '../../shared/widgets/custom_button.dart';
import 'assessment_result_screen.dart';

class LiveAssessmentScreen extends StatefulWidget {
  final Map<String, dynamic> testData;

  const LiveAssessmentScreen({
    super.key,
    required this.testData,
  });

  @override
  State<LiveAssessmentScreen> createState() => _LiveAssessmentScreenState();
}

class _LiveAssessmentScreenState extends State<LiveAssessmentScreen> {
  int _countdown = 3;
  bool _isCountingDown = true;
  bool _isRunning = false;
  Timer? _timer;

  // Test metrics
  int _elapsedMilliseconds = 0;
  int _reactionTapsCount = 0;
  final List<int> _reactionTimesMs = [];
  DateTime? _stimulusStartTime;
  bool _stimulusActive = false;

  // Reaction target position (0.0 to 1.0)
  double _targetX = 0.5;
  double _targetY = 0.5;

  final Random _random = Random();

  @override
  void initState() {
    super.initState();
    _startCountdown();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _startCountdown() {
    FeedbackService.playCountdownBeep(_countdown);

    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (_countdown > 1) {
        setState(() {
          _countdown--;
        });
        FeedbackService.playCountdownBeep(_countdown);
      } else {
        t.cancel();
        FeedbackService.playGoBeep();
        setState(() {
          _isCountingDown = false;
          _isRunning = true;
        });
        _startLiveTestTimer();
      }
    });
  }

  void _startLiveTestTimer() {
    final type = widget.testData['type'] as String;

    _timer = Timer.periodic(const Duration(milliseconds: 50), (t) {
      if (_isRunning) {
        setState(() {
          _elapsedMilliseconds += 50;
        });
      }
    });

    if (type == 'Reaction') {
      _triggerNextReactionStimulus();
    }
  }

  void _triggerNextReactionStimulus() {
    if (!_isRunning) return;

    setState(() {
      _stimulusActive = false;
    });

    final delayMs = 1200 + _random.nextInt(1800);
    Future.delayed(Duration(milliseconds: delayMs), () {
      if (mounted && _isRunning) {
        setState(() {
          _targetX = 0.2 + _random.nextDouble() * 0.6;
          _targetY = 0.3 + _random.nextDouble() * 0.4;
          _stimulusActive = true;
          _stimulusStartTime = DateTime.now();
        });
      }
    });
  }

  void _onReactionTap() {
    if (!_stimulusActive || _stimulusStartTime == null) return;

    FeedbackService.playTapFeedback();

    final reactionMs = DateTime.now().difference(_stimulusStartTime!).inMilliseconds;
    _reactionTimesMs.add(reactionMs);
    _reactionTapsCount++;

    if (_reactionTapsCount >= 5) {
      _finishTest();
    } else {
      _triggerNextReactionStimulus();
    }
  }

  void _finishTest() async {
    _timer?.cancel();
    FeedbackService.playCompletionFeedback();

    setState(() {
      _isRunning = false;
    });

    final authService = Provider.of<AuthService>(context, listen: false);
    final type = widget.testData['type'] as String;
    final metricUnit = widget.testData['metricUnit'] as String;

    double rawMetric = 0.0;

    if (type == 'Reaction') {
      if (_reactionTimesMs.isNotEmpty) {
        rawMetric =
            _reactionTimesMs.reduce((a, b) => a + b) / _reactionTimesMs.length;
      } else {
        rawMetric = 240.0;
      }
    } else if (type == 'Speed') {
      rawMetric = double.parse((_elapsedMilliseconds / 1000.0).toStringAsFixed(2));
      if (rawMetric < 3.6) rawMetric = 4.2;
    } else if (type == 'Agility') {
      rawMetric = double.parse((_elapsedMilliseconds / 1000.0).toStringAsFixed(2));
      if (rawMetric < 4.0) rawMetric = 5.1;
    } else if (type == 'Endurance') {
      rawMetric = double.parse((_elapsedMilliseconds / 1000.0).toStringAsFixed(1));
      if (rawMetric < 30) rawMetric = 180.0;
    } else {
      // Balance
      rawMetric = double.parse((_elapsedMilliseconds / 1000.0).toStringAsFixed(1));
      if (rawMetric < 5) rawMetric = 42.0;
    }

    final normalized = ScoringEngine.normalizeScore(type, rawMetric);
    final rating = ScoringEngine.getPerformanceRating(normalized);

    final result = AssessmentResult(
      id: DateTime.now().millisecondsSinceEpoch.toString(),
      userId: authService.currentProfile?.id ?? 'athlete_001',
      type: type,
      rawMetric: rawMetric,
      metricUnit: metricUnit,
      normalizedScore: normalized,
      performanceRating: rating,
      strengthHighlight: 'High movement force and control',
      focusArea: 'Form consistency under fatigue',
      timestamp: DateTime.now(),
      isDemoMode: authService.isDemoMode || !authService.isConfigured,
    );

    // Save if configured
    if (authService.isConfigured && authService.firebaseUser != null) {
      await FirestoreService().saveAssessmentResult(result);
    }

    // Update profile local state
    final profile = authService.currentProfile;
    if (profile != null) {
      final scores = Map<String, double>.from(profile.attributeScores);
      scores[type] = normalized;
      final overall = ScoringEngine.calculateOverallScore(scores);

      authService.updateProfile(
        profile.copyWith(
          overallScore: overall,
          attributeScores: scores,
        ),
      );
    }

    if (mounted) {
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(
          builder: (_) => AssessmentResultScreen(result: result),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final type = widget.testData['type'] as String;
    final color = widget.testData['color'] as Color;

    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        child: Stack(
          children: [
            // Background Live Simulation Area
            Column(
              children: [
                // Top Status Bar
                Padding(
                  padding: const EdgeInsets.all(20.0),
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                        decoration: BoxDecoration(
                          color: color.withValues(alpha: 0.2),
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(color: color),
                        ),
                        child: Text(
                          '$type TEST IN PROGRESS',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                            color: color,
                          ),
                        ),
                      ),
                      const Spacer(),
                      IconButton(
                        icon: const Icon(Icons.close_rounded, color: AppColors.textMuted),
                        onPressed: () => Navigator.of(context).pop(),
                      ),
                    ],
                  ),
                ),

                // Main Metric Display
                Expanded(
                  child: Center(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          (_elapsedMilliseconds / 1000.0).toStringAsFixed(2),
                          style: const TextStyle(
                            fontSize: 72,
                            fontWeight: FontWeight.w900,
                            color: AppColors.textPrimary,
                            letterSpacing: -2,
                          ),
                        ),
                        const Text(
                          'ELAPSED SECONDS',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                            letterSpacing: 1.5,
                            color: AppColors.textMuted,
                          ),
                        ),
                        if (type == 'Reaction') ...[
                          const SizedBox(height: 16),
                          Text(
                            'Stimulus Reps Completed: $_reactionTapsCount / 5',
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              color: AppColors.accentGold,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),

                // Bottom Stop / Complete Controls
                Padding(
                  padding: const EdgeInsets.all(24.0),
                  child: CustomButton(
                    text: 'COMPLETE TEST',
                    icon: Icons.check_circle_rounded,
                    backgroundColor: AppColors.secondary,
                    onPressed: _finishTest,
                  ),
                ),
              ],
            ),

            // Reaction Target Tap Stimulus (Overlay if Reaction Test)
            if (type == 'Reaction' && _stimulusActive && !_isCountingDown)
              Positioned(
                left: MediaQuery.of(context).size.width * _targetX - 45,
                top: MediaQuery.of(context).size.height * _targetY - 45,
                child: GestureDetector(
                  onTap: _onReactionTap,
                  child: Container(
                    width: 90,
                    height: 90,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: AppColors.accentGold,
                      boxShadow: [
                        BoxShadow(
                          color: AppColors.accentGold.withValues(alpha: 0.6),
                          blurRadius: 24,
                          spreadRadius: 6,
                        ),
                      ],
                    ),
                    child: const Center(
                      child: Text(
                        'TAP!',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w900,
                          color: Colors.black,
                        ),
                      ),
                    ),
                  ),
                ),
              ),

            // 3-2-1 Countdown Overlay
            if (_isCountingDown)
              Container(
                color: Colors.black.withValues(alpha: 0.85),
                child: Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        '$_countdown',
                        style: TextStyle(
                          fontSize: 120,
                          fontWeight: FontWeight.w900,
                          color: color,
                        ),
                      ),
                      const SizedBox(height: 16),
                      const Text(
                        'GET READY!',
                        style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.bold,
                          letterSpacing: 2.0,
                          color: AppColors.textPrimary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
