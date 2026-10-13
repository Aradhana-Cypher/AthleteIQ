import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../app/theme/app_colors.dart';
import '../../core/services/auth_service.dart';
import '../../shared/widgets/custom_button.dart';
import '../../shared/widgets/custom_card.dart';
import '../auth/login_screen.dart';
import '../progress/progress_tracking_screen.dart';
import 'profile_setup_screen.dart';

class ProfileScreen extends StatelessWidget {
  const ProfileScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final authService = Provider.of<AuthService>(context);
    final profile = authService.currentProfile;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('Athlete Profile'),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // User Card Header
              CustomCard(
                padding: const EdgeInsets.all(20),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: const BoxDecoration(
                        shape: BoxShape.circle,
                        color: AppColors.surfaceLight,
                      ),
                      child: const Icon(Icons.person_rounded, size: 40, color: AppColors.primary),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            profile?.name ?? 'Athlete',
                            style: const TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.bold,
                              color: AppColors.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            profile?.email ?? '',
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

              // Physical Characteristics Card
              const Text(
                'Physical Profile Data',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                  color: AppColors.textPrimary,
                ),
              ),

              const SizedBox(height: 12),

              CustomCard(
                child: Column(
                  children: [
                    _DetailRow(title: 'Age', value: '${profile?.age ?? 21} years'),
                    const Divider(color: AppColors.surfaceLight, height: 20),
                    _DetailRow(title: 'Gender', value: profile?.gender ?? 'Male'),
                    const Divider(color: AppColors.surfaceLight, height: 20),
                    _DetailRow(title: 'Height', value: '${profile?.height ?? 178} cm'),
                    const Divider(color: AppColors.surfaceLight, height: 20),
                    _DetailRow(title: 'Weight', value: '${profile?.weight ?? 72} kg'),
                    const Divider(color: AppColors.surfaceLight, height: 20),
                    _DetailRow(title: 'Preferred Sport', value: profile?.preferredSport ?? 'Football'),
                    const Divider(color: AppColors.surfaceLight, height: 20),
                    _DetailRow(title: 'Fitness Level', value: profile?.fitnessLevel ?? 'Intermediate'),
                    const Divider(color: AppColors.surfaceLight, height: 20),
                    _DetailRow(title: 'Athletic Goal', value: profile?.athleticGoal ?? 'General Development'),
                  ],
                ),
              ),

              const SizedBox(height: 20),

              // Navigation Actions
              CustomCard(
                onTap: () {
                  Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => const ProfileSetupScreen()),
                  );
                },
                child: const Row(
                  children: [
                    Icon(Icons.edit_rounded, color: AppColors.primary),
                    SizedBox(width: 14),
                    Text(
                      'Edit Profile Information',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 15,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    Spacer(),
                    Icon(Icons.chevron_right_rounded, color: AppColors.textMuted),
                  ],
                ),
              ),

              const SizedBox(height: 12),

              CustomCard(
                onTap: () {
                  Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => const ProgressTrackingScreen()),
                  );
                },
                child: const Row(
                  children: [
                    Icon(Icons.history_rounded, color: AppColors.secondary),
                    SizedBox(width: 14),
                    Text(
                      'View Historical Assessment Logs',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 15,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    Spacer(),
                    Icon(Icons.chevron_right_rounded, color: AppColors.textMuted),
                  ],
                ),
              ),

              const SizedBox(height: 28),

              // Logout Button
              CustomButton(
                text: 'LOG OUT',
                icon: Icons.logout_rounded,
                isOutlined: true,
                backgroundColor: AppColors.danger,
                textColor: AppColors.danger,
                onPressed: () async {
                  await authService.signOut();
                  if (context.mounted) {
                    Navigator.of(context).pushAndRemoveUntil(
                      MaterialPageRoute(builder: (_) => const LoginScreen()),
                      (route) => false,
                    );
                  }
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DetailRow extends StatelessWidget {
  final String title;
  final String value;

  const _DetailRow({required this.title, required this.value});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          title,
          style: const TextStyle(fontSize: 14, color: AppColors.textSecondary),
        ),
        Text(
          value,
          style: const TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.bold,
            color: AppColors.textPrimary,
          ),
        ),
      ],
    );
  }
}
