import 'package:flutter/material.dart';
import '../../app/theme/app_colors.dart';

class ScoreRing extends StatelessWidget {
  final double score; // 0-100
  final double size;
  final String label;

  const ScoreRing({
    super.key,
    required this.score,
    this.size = 140.0,
    this.label = 'OVERALL SCORE',
  });

  @override
  Widget build(BuildContext context) {
    final clampedScore = score.clamp(0.0, 100.0);
    final percentage = clampedScore / 100.0;

    Color ringColor = AppColors.primary;
    if (clampedScore >= 85) {
      ringColor = AppColors.secondary;
    } else if (clampedScore >= 70) {
      ringColor = AppColors.primary;
    } else if (clampedScore >= 55) {
      ringColor = AppColors.accentGold;
    } else {
      ringColor = AppColors.danger;
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          width: size,
          height: size,
          child: Stack(
            alignment: Alignment.center,
            children: [
              SizedBox(
                width: size,
                height: size,
                child: CircularProgressIndicator(
                  value: percentage,
                  strokeWidth: 10,
                  backgroundColor: AppColors.surfaceLight,
                  valueColor: AlwaysStoppedAnimation<Color>(ringColor),
                ),
              ),
              Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    clampedScore > 0 ? '${clampedScore.round()}' : '--',
                    style: TextStyle(
                      fontSize: size * 0.28,
                      fontWeight: FontWeight.bold,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  Text(
                    '/ 100',
                    style: TextStyle(
                      fontSize: size * 0.12,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        if (label.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text(
            label,
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              letterSpacing: 1.2,
              color: AppColors.textMuted,
            ),
          ),
        ],
      ],
    );
  }
}
