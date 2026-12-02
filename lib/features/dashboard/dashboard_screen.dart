import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../app/theme/app_colors.dart';
import '../../core/services/auth_service.dart';
import '../../shared/widgets/custom_button.dart';
import '../../shared/widgets/custom_card.dart';
import '../../shared/widgets/score_ring.dart';
import '../../shared/widgets/stat_chip.dart';
import '../../shared/widgets/demo_mode_banner.dart';
import '../assessment/assessment_selection_screen.dart';
import '../performance/performance_analysis_screen.dart';
import '../training/training_plan_screen.dart';
import '../ai_coach/ai_coach_screen.dart';
import '../profile/profile_screen.dart';
import '../profile/profile_setup_screen.dart';
import '../recommendation/sport_recommendation_screen.dart';

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key});

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  int _currentIndex = 0;

  @override
  Widget build(BuildContext context) {
    final authService = Provider.of<AuthService>(context);

    final List<Widget> pages = [
      _HomeTab(
        onStartAssessment: () => setState(() => _currentIndex = 1),
        onAskAICoach: () => setState(() => _currentIndex = 4),
        onViewRecommendations: () {
          Navigator.of(context).push(
            MaterialPageRoute(builder: (_) => const SportRecommendationScreen()),
          );
        },
      ),
      const AssessmentSelectionScreen(),
      const PerformanceAnalysisScreen(),
      const TrainingPlanScreen(),
      const AICoachScreen(),
    ];

    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        child: Column(
          children: [
            if (authService.isDemoMode || !authService.isConfigured)
              const DemoModeBanner(),
            Expanded(
              child: IndexedStack(
                index: _currentIndex,
                children: pages,
              ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: BottomNavigationBar(
        currentIndex: _currentIndex,
        onTap: (index) => setState(() => _currentIndex = index),
        selectedFontSize: 12,
        unselectedFontSize: 11,
        items: const [
          BottomNavigationBarItem(icon: Icon(Icons.home_rounded), label: 'Home'),
          BottomNavigationBarItem(icon: Icon(Icons.fitness_center_rounded), label: 'Assess'),
          BottomNavigationBarItem(icon: Icon(Icons.insights_rounded), label: 'Analytics'),
          BottomNavigationBarItem(icon: Icon(Icons.directions_run_rounded), label: 'Training'),
          BottomNavigationBarItem(icon: Icon(Icons.smart_toy_rounded), label: 'AI Coach'),
        ],
      ),
    );
  }
}

class _HomeTab extends StatelessWidget {
  final VoidCallback onStartAssessment;
  final VoidCallback onAskAICoach;
  final VoidCallback onViewRecommendations;

  const _HomeTab({
    required this.onStartAssessment,
    required this.onAskAICoach,
    required this.onViewRecommendations,
  });

  @override
  Widget build(BuildContext context) {
    final authService = Provider.of<AuthService>(context);
    final profile = authService.currentProfile;
    final hasAssessment = profile?.hasCompletedAssessment ?? false;
    final scores = profile?.attributeScores ?? {};

    return SingleChildScrollView(
      padding: const EdgeInsets.all(20.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header Bar
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Hello, ${profile?.name ?? "Athlete"} 👋',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.bold,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${profile?.preferredSport ?? "General Sports"} • ${profile?.fitnessLevel ?? "Intermediate"}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 13,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              GestureDetector(
                onTap: () {
                  Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => const ProfileScreen()),
                  );
                },
                child: Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: AppColors.surface,
                    border: Border.all(color: AppColors.primary, width: 1.5),
                  ),
                  child: const Icon(
                    Icons.person_rounded,
                    color: AppColors.primary,
                    size: 24,
                  ),
                ),
              ),
            ],
          ),

          const SizedBox(height: 20),

          // Profile State Banner: Loading, Cloud Sync Error, or Initial Setup Needed
          if (authService.isProfileLoading) ...[
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              margin: const EdgeInsets.only(bottom: 16),
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: AppColors.surfaceLight),
              ),
              child: const Row(
                children: [
                  SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      valueColor: AlwaysStoppedAnimation<Color>(AppColors.primary),
                    ),
                  ),
                  SizedBox(width: 10),
                  Text(
                    'Syncing athlete profile with cloud...',
                    style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
                  ),
                ],
              ),
            ),
          ] else if (authService.profileError != null) ...[
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              margin: const EdgeInsets.only(bottom: 16),
              decoration: BoxDecoration(
                color: AppColors.danger.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: AppColors.danger.withValues(alpha: 0.3)),
              ),
              child: Row(
                children: [
                  const Icon(Icons.cloud_off_rounded, size: 18, color: AppColors.danger),
                  const SizedBox(width: 10),
                  const Expanded(
                    child: Text(
                      'Could not sync profile with cloud.',
                      style: TextStyle(fontSize: 12, color: AppColors.textPrimary),
                    ),
                  ),
                  TextButton(
                    onPressed: () => authService.refreshProfile(),
                    child: const Text(
                      'RETRY',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        color: AppColors.danger,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ] else if (profile == null &&
              authService.firebaseUser != null &&
              !authService.isDemoMode) ...[
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              margin: const EdgeInsets.only(bottom: 16),
              decoration: BoxDecoration(
                color: AppColors.primary.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppColors.primary.withValues(alpha: 0.4)),
              ),
              child: Row(
                children: [
                  const Icon(Icons.app_registration_rounded, size: 22, color: AppColors.primary),
                  const SizedBox(width: 12),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Profile Setup Required',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.bold,
                            color: AppColors.textPrimary,
                          ),
                        ),
                        SizedBox(height: 2),
                        Text(
                          'Set your sport, age, and goals to unlock tailored scoring.',
                          style: TextStyle(fontSize: 11, color: AppColors.textSecondary),
                        ),
                      ],
                    ),
                  ),
                  ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.primary,
                      foregroundColor: Colors.black,
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      textStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                    ),
                    onPressed: () {
                      Navigator.of(context).push(
                        MaterialPageRoute(builder: (_) => const ProfileSetupScreen()),
                      );
                    },
                    child: const Text('SETUP'),
                  ),
                ],
              ),
            ),
          ],

          // Main Card: Score or First Assessment Prompt
          CustomCard(
            padding: const EdgeInsets.all(24),
            child: hasAssessment
                ? Column(
                    children: [
                      ScoreRing(
                        score: profile?.overallScore ?? 0.0,
                        size: 150,
                      ),
                      const SizedBox(height: 24),
                      const Text(
                        'ATHLETIC PERFORMANCE SUMMARY',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          letterSpacing: 1.2,
                          color: AppColors.textMuted,
                        ),
                      ),
                      const SizedBox(height: 16),
                      // 5 Attribute Skill Chips
                      StatChip(
                        title: '⚡ Speed',
                        score: scores['Speed'] ?? 0.0,
                        icon: Icons.bolt_rounded,
                        color: AppColors.primary,
                      ),
                      const SizedBox(height: 10),
                      StatChip(
                        title: '🔄 Agility',
                        score: scores['Agility'] ?? 0.0,
                        icon: Icons.loop_rounded,
                        color: AppColors.secondary,
                      ),
                      const SizedBox(height: 10),
                      StatChip(
                        title: '⏱️ Reaction',
                        score: scores['Reaction'] ?? 0.0,
                        icon: Icons.timer_rounded,
                        color: AppColors.accentGold,
                      ),
                      const SizedBox(height: 10),
                      StatChip(
                        title: '❤️ Endurance',
                        score: scores['Endurance'] ?? 0.0,
                        icon: Icons.favorite_rounded,
                        color: AppColors.danger,
                      ),
                      const SizedBox(height: 10),
                      StatChip(
                        title: '⚖️ Balance',
                        score: scores['Balance'] ?? 0.0,
                        icon: Icons.balance_rounded,
                        color: AppColors.indigo,
                      ),
                    ],
                  )
                : Column(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(20),
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: AppColors.primary.withValues(alpha: 0.15),
                        ),
                        child: const Icon(
                          Icons.fitness_center_rounded,
                          size: 48,
                          color: AppColors.primary,
                        ),
                      ),
                      const SizedBox(height: 16),
                      const Text(
                        'Unlock Your Athletic Profile',
                        style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.bold,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 8),
                      const Text(
                        'Complete your first physical assessment to evaluate Speed, Agility, Reaction, Endurance, and Balance.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 14,
                          color: AppColors.textSecondary,
                          height: 1.4,
                        ),
                      ),
                      const SizedBox(height: 20),
                      CustomButton(
                        text: 'START FIRST ASSESSMENT',
                        icon: Icons.play_arrow_rounded,
                        onPressed: onStartAssessment,
                      ),
                    ],
                  ),
          ),

          const SizedBox(height: 20),

          // Primary CTA Quick Actions
          LayoutBuilder(
            builder: (context, constraints) {
              final isVeryNarrow = constraints.maxWidth < 340;
              return Row(
                children: [
                  Expanded(
                    child: CustomButton(
                      text: 'ASSESS NOW',
                      icon: Icons.bolt_rounded,
                      fontSize: isVeryNarrow ? 13 : 14,
                      iconSize: isVeryNarrow ? 18 : 20,
                      padding: EdgeInsets.symmetric(
                        horizontal: isVeryNarrow ? 8 : 12,
                        vertical: 14,
                      ),
                      onPressed: onStartAssessment,
                    ),
                  ),
                  SizedBox(width: isVeryNarrow ? 8 : 12),
                  Expanded(
                    child: CustomButton(
                      text: 'ASK AI COACH',
                      icon: Icons.smart_toy_rounded,
                      isOutlined: true,
                      fontSize: isVeryNarrow ? 13 : 14,
                      iconSize: isVeryNarrow ? 18 : 20,
                      padding: EdgeInsets.symmetric(
                        horizontal: isVeryNarrow ? 8 : 12,
                        vertical: 14,
                      ),
                      onPressed: onAskAICoach,
                    ),
                  ),
                ],
              );
            },
          ),

          const SizedBox(height: 24),

          // Sport Recommendation Preview Card
          CustomCard(
            onTap: onViewRecommendations,
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppColors.secondary.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(Icons.emoji_events_rounded, color: AppColors.secondary, size: 28),
                ),
                const SizedBox(width: 16),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Sport Suitability Analysis',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 16,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      SizedBox(height: 2),
                      Text(
                        'Compare physical score match across 10 major sports',
                        style: TextStyle(
                          fontSize: 12,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                const Icon(Icons.chevron_right_rounded, color: AppColors.textMuted),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
