import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../app/theme/app_colors.dart';
import '../../core/services/auth_service.dart';
import '../../core/services/firestore_service.dart';
import '../../models/assessment_result.dart';
import '../../shared/widgets/custom_button.dart';
import '../../shared/widgets/custom_card.dart';

import 'widgets/assessment_comparison_widget.dart';
import 'widgets/progress_line_chart.dart';

class ProgressTrackingScreen extends StatelessWidget {
  const ProgressTrackingScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final authService = Provider.of<AuthService>(context);

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('Performance Progress & History'),
      ),
      body: SafeArea(
        child: StreamBuilder<List<AssessmentResult>>(
          stream: authService.isConfigured && authService.firebaseUser != null
              ? FirestoreService().getAssessmentHistory(authService.firebaseUser!.uid)
              : Stream.value([
                  // Sample progression for Demo Mode (Session N+1: 7 days ago)
                  AssessmentResult(
                    id: '1',
                    userId: 'demo',
                    type: 'Speed',
                    rawMetric: 4.1,
                    metricUnit: 's',
                    normalizedScore: 88.0,
                    performanceRating: 'Excellent',
                    strengthHighlight: 'Explosive acceleration',
                    focusArea: 'Stride rate',
                    timestamp: DateTime.now().subtract(const Duration(days: 7)),
                  ),
                  AssessmentResult(
                    id: '2',
                    userId: 'demo',
                    type: 'Agility',
                    rawMetric: 5.4,
                    metricUnit: 's',
                    normalizedScore: 72.0,
                    performanceRating: 'Good',
                    strengthHighlight: 'Quicker direction cuts',
                    focusArea: 'Footwork speed',
                    timestamp: DateTime.now().subtract(const Duration(days: 7)),
                  ),
                  AssessmentResult(
                    id: '3',
                    userId: 'demo',
                    type: 'Reaction',
                    rawMetric: 210.0,
                    metricUnit: 'ms',
                    normalizedScore: 82.0,
                    performanceRating: 'Excellent',
                    strengthHighlight: 'Fast visual response',
                    focusArea: 'Anticipation timing',
                    timestamp: DateTime.now().subtract(const Duration(days: 7)),
                  ),
                  AssessmentResult(
                    id: '4',
                    userId: 'demo',
                    type: 'Endurance',
                    rawMetric: 180.0,
                    metricUnit: 's',
                    normalizedScore: 65.0,
                    performanceRating: 'Average',
                    strengthHighlight: 'Aerobic base strength',
                    focusArea: 'Pacing strategy',
                    timestamp: DateTime.now().subtract(const Duration(days: 7)),
                  ),
                  AssessmentResult(
                    id: '5',
                    userId: 'demo',
                    type: 'Balance',
                    rawMetric: 35.0,
                    metricUnit: 's',
                    normalizedScore: 70.0,
                    performanceRating: 'Good',
                    strengthHighlight: 'Single leg stabilization',
                    focusArea: 'Core engagement',
                    timestamp: DateTime.now().subtract(const Duration(days: 7)),
                  ),

                  // Sample baseline for Demo Mode (Session N: 14 days ago)
                  AssessmentResult(
                    id: '6',
                    userId: 'demo',
                    type: 'Speed',
                    rawMetric: 4.8,
                    metricUnit: 's',
                    normalizedScore: 70.0,
                    performanceRating: 'Good',
                    strengthHighlight: 'Solid start drive',
                    focusArea: 'Sprint mechanics',
                    timestamp: DateTime.now().subtract(const Duration(days: 14)),
                  ),
                  AssessmentResult(
                    id: '7',
                    userId: 'demo',
                    type: 'Agility',
                    rawMetric: 5.8,
                    metricUnit: 's',
                    normalizedScore: 65.0,
                    performanceRating: 'Average',
                    strengthHighlight: 'Deceleration control',
                    focusArea: 'Hip turnover',
                    timestamp: DateTime.now().subtract(const Duration(days: 14)),
                  ),
                  AssessmentResult(
                    id: '8',
                    userId: 'demo',
                    type: 'Reaction',
                    rawMetric: 260.0,
                    metricUnit: 'ms',
                    normalizedScore: 68.0,
                    performanceRating: 'Good',
                    strengthHighlight: 'Consistent reflex',
                    focusArea: 'Peripheral vision',
                    timestamp: DateTime.now().subtract(const Duration(days: 14)),
                  ),
                  AssessmentResult(
                    id: '9',
                    userId: 'demo',
                    type: 'Endurance',
                    rawMetric: 120.0,
                    metricUnit: 's',
                    normalizedScore: 50.0,
                    performanceRating: 'Average',
                    strengthHighlight: 'Initial stamina',
                    focusArea: 'VO2 max development',
                    timestamp: DateTime.now().subtract(const Duration(days: 14)),
                  ),
                  AssessmentResult(
                    id: '10',
                    userId: 'demo',
                    type: 'Balance',
                    rawMetric: 25.0,
                    metricUnit: 's',
                    normalizedScore: 55.0,
                    performanceRating: 'Average',
                    strengthHighlight: 'Static posture control',
                    focusArea: 'Ankle stability',
                    timestamp: DateTime.now().subtract(const Duration(days: 14)),
                  ),
                ]),
          builder: (context, snapshot) {
            final history = snapshot.data ?? [];

            if (history.isEmpty) {
              return Padding(
                padding: const EdgeInsets.all(24.0),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Icon(Icons.analytics_rounded, size: 64, color: AppColors.primary),
                    const SizedBox(height: 16),
                    const Text(
                      'No Historical Assessments Yet',
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'Complete your initial physical assessments and re-assess periodically to track performance improvement over time.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: AppColors.textSecondary, height: 1.4),
                    ),
                    const SizedBox(height: 24),
                    CustomButton(
                      text: 'START NEW ASSESSMENT',
                      icon: Icons.play_arrow_rounded,
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                  ],
                ),
              );
            }

            return ListView(
              padding: const EdgeInsets.all(20.0),
              children: [
                // Header Summary Card
                CustomCard(
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: AppColors.primary.withValues(alpha: 0.15),
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(Icons.trending_up_rounded, color: AppColors.primary, size: 32),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Assessment History Log',
                              style: TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.bold,
                                color: AppColors.textPrimary,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'Total Tests Completed: ${history.length}',
                              style: const TextStyle(
                                fontSize: 13,
                                color: AppColors.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 20),

                // Interactive Progress Line Chart
                ProgressLineChartWidget(history: history),

                const SizedBox(height: 20),

                // Assessment N vs N+1 Comparative Analytics
                AssessmentComparisonWidget(history: history),

                const SizedBox(height: 20),

                const Text(
                  'Historical Test Logs',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: AppColors.textPrimary,
                  ),
                ),

                const SizedBox(height: 12),

                ListView.separated(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: history.length,
                  separatorBuilder: (_, i) => const SizedBox(height: 12),
                  itemBuilder: (context, index) {
                    final item = history[index];
                    return CustomCard(
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: AppColors.surfaceLight,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Icon(
                              _getIconForType(item.type),
                              color: AppColors.primary,
                            ),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '${item.type} Assessment',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 16,
                                    color: AppColors.textPrimary,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  'Raw: ${item.rawMetric} ${item.metricUnit} • ${item.performanceRating}',
                                  style: const TextStyle(
                                    fontSize: 12,
                                    color: AppColors.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Text(
                            '${item.normalizedScore.round()}',
                            style: const TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.w900,
                              color: AppColors.primary,
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  IconData _getIconForType(String type) {
    switch (type.toLowerCase()) {
      case 'speed':
        return Icons.bolt_rounded;
      case 'agility':
        return Icons.loop_rounded;
      case 'reaction':
        return Icons.timer_rounded;
      case 'endurance':
        return Icons.favorite_rounded;
      case 'balance':
        return Icons.balance_rounded;
      default:
        return Icons.fitness_center_rounded;
    }
  }
}
