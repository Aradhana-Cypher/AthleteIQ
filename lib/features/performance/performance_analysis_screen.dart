import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../app/theme/app_colors.dart';
import '../../core/services/auth_service.dart';
import '../../core/utils/scoring_engine.dart';
import '../../shared/widgets/custom_button.dart';
import '../../shared/widgets/custom_card.dart';
import '../../shared/widgets/radar_chart_widget.dart';
import '../../shared/widgets/score_ring.dart';
import '../recommendation/sport_recommendation_screen.dart';

class PerformanceAnalysisScreen extends StatelessWidget {
  const PerformanceAnalysisScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final authService = Provider.of<AuthService>(context);
    final profile = authService.currentProfile;
    final scores = profile?.attributeScores ?? {};
    final eval = ScoringEngine.evaluateStrengthsAndWeaknesses(scores);
    final strengths = eval['strengths'] ?? [];
    final weaknesses = eval['weaknesses'] ?? [];

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('Athletic Performance Profile'),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Overall Athletic Score Ring
              Center(
                child: ScoreRing(
                  score: profile?.overallScore ?? 0.0,
                  size: 150,
                  label: 'OVERALL ATHLETIC INDEX',
                ),
              ),

              const SizedBox(height: 24),

              const Text(
                '5-Attribute Pentagon Radar Chart',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: AppColors.textPrimary,
                ),
              ),

              const SizedBox(height: 12),

              // Radar Chart Card
              CustomCard(
                padding: const EdgeInsets.all(16),
                child: RadarChartWidget(attributeScores: scores),
              ),

              const SizedBox(height: 24),

              // Strengths & Focus Areas Section
              Row(
                children: [
                  // Strengths
                  Expanded(
                    child: CustomCard(
                      borderColor: AppColors.secondary,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Row(
                            children: [
                              Icon(Icons.bolt_rounded, color: AppColors.secondary, size: 20),
                              SizedBox(width: 6),
                              Text(
                                'STRENGTHS',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold,
                                  color: AppColors.secondary,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          if (strengths.isEmpty)
                            const Text('No data yet', style: TextStyle(color: AppColors.textMuted))
                          else
                            ...strengths.map(
                              (s) => Padding(
                                padding: const EdgeInsets.only(bottom: 6.0),
                                child: Text(
                                  '• $s (${scores[s]?.round() ?? 0})',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 14,
                                    color: AppColors.textPrimary,
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),

                  const SizedBox(width: 12),

                  // Weaknesses / Focus Areas
                  Expanded(
                    child: CustomCard(
                      borderColor: AppColors.accentGold,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Row(
                            children: [
                              Icon(Icons.center_focus_strong_rounded, color: AppColors.accentGold, size: 20),
                              SizedBox(width: 6),
                              Text(
                                'FOCUS AREAS',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold,
                                  color: AppColors.accentGold,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          if (weaknesses.isEmpty)
                            const Text('No data yet', style: TextStyle(color: AppColors.textMuted))
                          else
                            ...weaknesses.map(
                              (w) => Padding(
                                padding: const EdgeInsets.only(bottom: 6.0),
                                child: Text(
                                  '• $w (${scores[w]?.round() ?? 0})',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 14,
                                    color: AppColors.textPrimary,
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),

              const SizedBox(height: 24),

              CustomButton(
                text: 'VIEW SPORT RECOMMENDATIONS',
                icon: Icons.emoji_events_rounded,
                onPressed: () {
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => const SportRecommendationScreen(),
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
