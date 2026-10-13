import 'package:flutter/material.dart';
import '../../app/theme/app_colors.dart';
import '../../shared/widgets/custom_card.dart';
import 'assessment_instructions_screen.dart';

class AssessmentSelectionScreen extends StatelessWidget {
  const AssessmentSelectionScreen({super.key});

  static final List<Map<String, dynamic>> assessments = [
    {
      'type': 'Speed',
      'title': '⚡ Speed Acceleration Test',
      'subtitle': 'Measure explosive movement speed and sprint velocity',
      'icon': Icons.bolt_rounded,
      'color': AppColors.primary,
      'metricUnit': 'seconds',
      'difficulty': 'High Exertion',
      'duration': '3 - 5 mins',
      'target': '30m Sprint',
    },
    {
      'type': 'Agility',
      'title': '🔄 Direction Change & Agility',
      'subtitle': 'Evaluate lateral movement efficiency and directional cuts',
      'icon': Icons.loop_rounded,
      'color': AppColors.secondary,
      'metricUnit': 'seconds',
      'difficulty': 'Moderate - High',
      'duration': '2 - 4 mins',
      'target': '5-10-5 Shuttle',
    },
    {
      'type': 'Reaction',
      'title': '⏱️ Reaction Time Test',
      'subtitle': 'Measure visual stimulus response time in milliseconds',
      'icon': Icons.timer_rounded,
      'color': AppColors.accentGold,
      'metricUnit': 'ms',
      'difficulty': 'Focus Required',
      'duration': '1 - 2 mins',
      'target': 'Visual Reaction',
    },
    {
      'type': 'Endurance',
      'title': '❤️ Sustained Endurance Test',
      'subtitle': 'Evaluate aerobic stamina and sustained effort capacity',
      'icon': Icons.favorite_rounded,
      'color': AppColors.danger,
      'metricUnit': 'seconds',
      'difficulty': 'High Endurance',
      'duration': '3 - 6 mins',
      'target': 'Tempo Shuttle',
    },
    {
      'type': 'Balance',
      'title': '⚖️ Balance & Stability Test',
      'subtitle': 'Measure core stability and single-leg balance control',
      'icon': Icons.balance_rounded,
      'color': AppColors.indigo,
      'metricUnit': 'seconds',
      'difficulty': 'Stability Focus',
      'duration': '2 - 3 mins',
      'target': 'Proprioceptive Stance',
    },
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('Select Physical Test'),
      ),
      body: SafeArea(
        child: ListView.separated(
          padding: const EdgeInsets.all(20.0),
          itemCount: assessments.length,
          separatorBuilder: (_, i) => const SizedBox(height: 16),
          itemBuilder: (context, index) {
            final test = assessments[index];
            final color = test['color'] as Color;

            return CustomCard(
              onTap: () {
                Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => AssessmentInstructionsScreen(testData: test),
                  ),
                );
              },
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: color.withValues(alpha: 0.15),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Icon(test['icon'] as IconData, color: color, size: 28),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              test['title'] as String,
                              style: const TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.bold,
                                color: AppColors.textPrimary,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              test['target'] as String,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: color,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const Icon(Icons.arrow_forward_ios_rounded, size: 16, color: AppColors.textMuted),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text(
                    test['subtitle'] as String,
                    style: const TextStyle(
                      fontSize: 13,
                      color: AppColors.textSecondary,
                      height: 1.3,
                    ),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      _ChipInfo(icon: Icons.speed_rounded, label: test['difficulty'] as String),
                      const SizedBox(width: 12),
                      _ChipInfo(icon: Icons.schedule_rounded, label: test['duration'] as String),
                    ],
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

class _ChipInfo extends StatelessWidget {
  final IconData icon;
  final String label;

  const _ChipInfo({required this.icon, required this.label});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 14, color: AppColors.textMuted),
        const SizedBox(width: 4),
        Text(
          label,
          style: const TextStyle(
            fontSize: 12,
            color: AppColors.textMuted,
          ),
        ),
      ],
    );
  }
}
