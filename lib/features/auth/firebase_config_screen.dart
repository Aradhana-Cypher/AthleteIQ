import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../app/theme/app_colors.dart';
import '../../core/services/auth_service.dart';
import '../../shared/widgets/custom_button.dart';
import '../../shared/widgets/custom_card.dart';
import '../dashboard/dashboard_screen.dart';

class FirebaseConfigScreen extends StatelessWidget {
  const FirebaseConfigScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final authService = Provider.of<AuthService>(context);

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('Firebase Status'),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Header Warning Banner
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: AppColors.accentGold.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: AppColors.accentGold),
                ),
                child: const Row(
                  children: [
                    Icon(Icons.warning_amber_rounded, color: AppColors.accentGold, size: 36),
                    SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Firebase Setup Required',
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                              color: AppColors.accentGold,
                            ),
                          ),
                          SizedBox(height: 4),
                          Text(
                            'Firebase Authentication & Cloud Firestore credentials are placeholder or unconfigured in firebase_options.dart.',
                            style: TextStyle(
                              fontSize: 13,
                              color: AppColors.textSecondary,
                              height: 1.3,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 24),

              const Text(
                'Production Architecture Rules',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: AppColors.textPrimary,
                ),
              ),

              const SizedBox(height: 12),

              const CustomCard(
                child: Column(
                  children: [
                    _RuleTile(
                      number: '1',
                      title: 'Primary Production Backend',
                      subtitle:
                          'AthleteIQ requires Firebase Authentication and Cloud Firestore for production user accounts and persistent athlete data.',
                    ),
                    Divider(color: AppColors.surfaceLight, height: 24),
                    _RuleTile(
                      number: '2',
                      title: 'Transparent Status',
                      subtitle:
                          'The application never silently substitutes Firebase credentials. Unconfigured states are explicitly displayed.',
                    ),
                    Divider(color: AppColors.surfaceLight, height: 24),
                    _RuleTile(
                      number: '3',
                      title: 'Explicit Demo Mode Available',
                      subtitle:
                          'You can explore the complete product workflow (Assessments, Radar Chart, Recommendations, Training & AI Coach) in explicitly labelled Demo Mode.',
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 28),

              // Action Buttons
              CustomButton(
                text: 'CONTINUE IN DEMO MODE (EXPLICIT)',
                icon: Icons.play_arrow_rounded,
                onPressed: () {
                  authService.enableExplicitDemoMode();
                  Navigator.of(context).pushReplacement(
                    MaterialPageRoute(builder: (_) => const DashboardScreen()),
                  );
                },
              ),

              const SizedBox(height: 12),

              const Center(
                child: Text(
                  'To connect live Firebase: update lib/core/config/firebase_options.dart with your Firebase Console credentials.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 12,
                    color: AppColors.textMuted,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RuleTile extends StatelessWidget {
  final String number;
  final String title;
  final String subtitle;

  const _RuleTile({
    required this.number,
    required this.title,
    required this.subtitle,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 28,
          height: 28,
          decoration: const BoxDecoration(
            shape: BoxShape.circle,
            color: AppColors.primary,
          ),
          child: Center(
            child: Text(
              number,
              style: const TextStyle(
                fontWeight: FontWeight.bold,
                color: Colors.black,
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
                title,
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 15,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                subtitle,
                style: const TextStyle(
                  fontSize: 13,
                  color: AppColors.textSecondary,
                  height: 1.4,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
