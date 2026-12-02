import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:provider/provider.dart';
import '../../app/theme/app_colors.dart';
import '../../core/constants/app_constants.dart';
import '../../core/services/auth_service.dart';
import '../../core/services/cache_service.dart';
import '../onboarding/onboarding_screen.dart';
import '../dashboard/dashboard_screen.dart';
import '../auth/firebase_config_screen.dart';
import '../auth/login_screen.dart';
import '../profile/profile_setup_screen.dart';

class SplashScreen extends StatefulWidget {
  final Duration minDisplayDuration;

  const SplashScreen({
    super.key,
    this.minDisplayDuration = const Duration(milliseconds: 1000),
  });

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> {
  @override
  void initState() {
    super.initState();
    _navigateToNext();
  }

  void _navigateToNext() async {
    final authService = Provider.of<AuthService>(context, listen: false);

    // Concurrently wait for the branding animation and the initial authentication state resolution
    final waitTasks = <Future<dynamic>>[
      authService.initialAuthReady.timeout(
        const Duration(seconds: 5),
        onTimeout: () {
          debugPrint('[SplashScreen] Auth resolution timed out, continuing with current state.');
        },
      ),
    ];

    if (widget.minDisplayDuration > Duration.zero) {
      waitTasks.add(Future.delayed(widget.minDisplayDuration));
    }

    await Future.wait(waitTasks);
    if (!mounted) return;

    if (authService.configStatus == FirebaseConfigStatus.unconfigured) {
      // Show explicit Firebase Config Screen if unconfigured
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(builder: (_) => const FirebaseConfigScreen()),
      );
      return;
    }

    if (authService.isAuthenticated) {
      if (authService.isDemoMode) {
        Navigator.of(context).pushReplacement(
          MaterialPageRoute(builder: (_) => const DashboardScreen()),
        );
        return;
      }

      // Live authenticated Firebase user
      if (authService.currentProfile == null && authService.profileError == null) {
        // Authenticated user needs initial profile setup
        Navigator.of(context).pushReplacement(
          MaterialPageRoute(builder: (_) => const ProfileSetupScreen()),
        );
      } else {
        // Authenticated user with existing profile (or offline fallback)
        Navigator.of(context).pushReplacement(
          MaterialPageRoute(builder: (_) => const DashboardScreen()),
        );
      }
      return;
    }

    // Unauthenticated: check onboarding status
    final hasCompletedOnboarding = await CacheService.isOnboardingCompleted();
    if (!mounted) return;

    if (hasCompletedOnboarding) {
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(builder: (_) => const LoginScreen()),
      );
    } else {
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(builder: (_) => const OnboardingScreen()),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      body: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: AppColors.primaryGradient,
                boxShadow: [
                  BoxShadow(
                    color: AppColors.primary.withValues(alpha: 0.4),
                    blurRadius: 30,
                    spreadRadius: 5,
                  ),
                ],
              ),
              child: const Icon(
                Icons.bolt_rounded,
                size: 64,
                color: Colors.black,
              ),
            )
                .animate()
                .scale(duration: 800.ms, curve: Curves.easeOutBack)
                .shimmer(delay: 800.ms, duration: 1200.ms),

            const SizedBox(height: 28),

            Text(
              AppConstants.appName,
              style: const TextStyle(
                fontSize: 36,
                fontWeight: FontWeight.w900,
                letterSpacing: 2.0,
                color: AppColors.textPrimary,
              ),
            ).animate().fadeIn(delay: 400.ms, duration: 600.ms),

            const SizedBox(height: 10),

            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 32.0),
              child: Text(
                AppConstants.appTagline,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w500,
                  letterSpacing: 1.1,
                  color: AppColors.primary,
                ),
              ),
            ).animate().fadeIn(delay: 700.ms, duration: 600.ms),

            const SizedBox(height: 48),

            const CircularProgressIndicator(
              valueColor: AlwaysStoppedAnimation<Color>(AppColors.primary),
              strokeWidth: 2.5,
            ).animate().fadeIn(delay: 1000.ms),
          ],
        ),
      ),
    );
  }
}
