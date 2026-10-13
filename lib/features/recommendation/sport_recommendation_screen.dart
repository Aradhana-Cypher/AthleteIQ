import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../app/theme/app_colors.dart';
import '../../core/services/auth_service.dart';
import '../../core/utils/recommendation_engine.dart';
import '../../shared/widgets/custom_card.dart';

class SportRecommendationScreen extends StatelessWidget {
  const SportRecommendationScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final authService = Provider.of<AuthService>(context);
    final profile = authService.currentProfile;
    final scores = profile?.attributeScores ?? {};
    final recommendations = RecommendationEngine.getSportRecommendations(scores);

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('Sport Recommendations'),
      ),
      body: SafeArea(
        child: ListView.separated(
          padding: const EdgeInsets.all(20.0),
          itemCount: recommendations.length,
          separatorBuilder: (_, i) => const SizedBox(height: 14),
          itemBuilder: (context, index) {
            final rec = recommendations[index];
            final rank = index + 1;

            Color badgeColor = AppColors.primary;
            if (rec.suitabilityPercentage >= 85) {
              badgeColor = AppColors.secondary;
            } else if (rec.suitabilityPercentage >= 72) {
              badgeColor = AppColors.primary;
            } else {
              badgeColor = AppColors.accentGold;
            }

            return CustomCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 32,
                        height: 32,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: badgeColor.withValues(alpha: 0.2),
                          border: Border.all(color: badgeColor),
                        ),
                        child: Center(
                          child: Text(
                            '#$rank',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 13,
                              color: badgeColor,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              rec.sportName,
                              style: const TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.bold,
                                color: AppColors.textPrimary,
                              ),
                            ),
                            Text(
                              rec.category,
                              style: TextStyle(
                                fontSize: 12,
                                color: badgeColor,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Text(
                        '${rec.suitabilityPercentage}%',
                        style: TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.w900,
                          color: badgeColor,
                        ),
                      ),
                    ],
                  ),

                  const SizedBox(height: 12),

                  Text(
                    rec.whyExplanation,
                    style: const TextStyle(
                      fontSize: 13,
                      color: AppColors.textSecondary,
                      height: 1.4,
                    ),
                  ),

                  const SizedBox(height: 12),

                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: rec.matchingAttributes
                        .map(
                          (attr) => Chip(
                            backgroundColor: AppColors.surfaceLight,
                            padding: EdgeInsets.zero,
                            label: Text(
                              attr,
                              style: const TextStyle(
                                fontSize: 11,
                                color: AppColors.textPrimary,
                              ),
                            ),
                          ),
                        )
                        .toList(),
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
