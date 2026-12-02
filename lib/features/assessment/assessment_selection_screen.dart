import 'package:flutter/material.dart';
import '../../app/theme/app_colors.dart';
import '../../shared/widgets/custom_card.dart';
import 'assessment_instructions_screen.dart';

class AssessmentSelectionScreen extends StatelessWidget {
  const AssessmentSelectionScreen({super.key});

  static final List<Map<String, dynamic>> assessments = [
    {
      'type': 'Speed',
      'title': '⚡ 30m Sprint Protocol',
      'subtitle': 'Timer-assisted sprint over a marked 30-meter straight course',
      'icon': Icons.bolt_rounded,
      'color': AppColors.primary,
      'metricUnit': 'seconds',
      'difficulty': 'Max Sprint Effort',
      'duration': '3 - 5 mins',
      'target': '30m Sprint',
    },
    {
      'type': 'Agility',
      'title': '🔄 5-10-5 Shuttle Protocol',
      'subtitle': 'Timer-assisted 3-cone pro agility shuttle with directional cuts',
      'icon': Icons.loop_rounded,
      'color': AppColors.secondary,
      'metricUnit': 'seconds',
      'difficulty': 'Moderate - High',
      'duration': '2 - 4 mins',
      'target': '5-10-5 Shuttle',
    },
    {
      'type': 'Reaction',
      'title': '⏱️ Touchscreen Reaction Test',
      'subtitle': 'Touchscreen visual stimulus response latency across 10 valid trials',
      'icon': Icons.timer_rounded,
      'color': AppColors.accentGold,
      'metricUnit': 'ms',
      'difficulty': 'Focus Required',
      'duration': '1 - 2 mins',
      'target': 'Visual Latency',
    },
    {
      'type': 'Endurance',
      'title': '❤️ Forearm Plank Hold',
      'subtitle': 'Timer-assisted core isometric endurance hold to loss of posture',
      'icon': Icons.favorite_rounded,
      'color': AppColors.danger,
      'metricUnit': 'seconds',
      'difficulty': 'Core Endurance',
      'duration': '2 - 5 mins',
      'target': 'Plank Hold',
    },
    {
      'type': 'Balance',
      'title': '⚖️ Single-Leg Stance Test',
      'subtitle': 'Timer-assisted unipedal stability hold to foot touch or sway break',
      'icon': Icons.balance_rounded,
      'color': AppColors.indigo,
      'metricUnit': 'seconds',
      'difficulty': 'Stability Focus',
      'duration': '1 - 3 mins',
      'target': 'Single-Leg Stance',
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
                  Wrap(
                    spacing: 12,
                    runSpacing: 6,
                    children: [
                      _ChipInfo(icon: Icons.speed_rounded, label: test['difficulty'] as String),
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
