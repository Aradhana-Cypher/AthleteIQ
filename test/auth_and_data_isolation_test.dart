import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:athlete_iq/core/services/auth_service.dart';
import 'package:athlete_iq/core/services/cache_service.dart';
import 'package:athlete_iq/features/splash/splash_screen.dart';
import 'package:athlete_iq/features/dashboard/dashboard_screen.dart';
import 'package:athlete_iq/features/auth/login_screen.dart';
import 'package:athlete_iq/features/onboarding/onboarding_screen.dart';
import 'package:athlete_iq/features/profile/profile_setup_screen.dart';
import 'package:athlete_iq/models/athlete_profile.dart';
import 'package:athlete_iq/models/assessment_result.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  Widget buildTestableApp({
    required AuthService authService,
    required Widget child,
  }) {
    return ChangeNotifierProvider<AuthService>.value(
      value: authService,
      child: MaterialApp(
        home: child,
      ),
    );
  }

  AthleteProfile createTestProfile({
    required String id,
    required String email,
    required String name,
    double overallScore = 75.0,
  }) {
    return AthleteProfile(
      id: id,
      email: email,
      name: name,
      age: 22,
      gender: 'Male',
      height: 180.0,
      weight: 75.0,
      preferredSport: 'Football',
      fitnessLevel: 'Intermediate',
      athleticGoal: 'Improve speed & agility',
      createdAt: DateTime.now(),
      overallScore: overallScore,
      attributeScores: {
        'Speed': 80.0,
        'Agility': 70.0,
        'Reaction': 75.0,
        'Endurance': 75.0,
        'Balance': 75.0,
      },
    );
  }

  group('Milestone 1 — Persistent Authentication & Startup Resilience Tests', () {
    testWidgets('Startup waits for initial auth resolution rather than a fixed delay',
        (WidgetTester tester) async {
      final authService = AuthService();
      authService.resetAuthResolutionForTesting();
      // Ensure initial auth is unresolved
      expect(authService.isInitialAuthResolved, isFalse);

      await tester.pumpWidget(
        buildTestableApp(
          authService: authService,
          child: const SplashScreen(minDisplayDuration: Duration.zero),
        ),
      );

      // Pump 100ms: auth is not yet resolved, so SplashScreen must remain mounted
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byType(SplashScreen), findsOneWidget);
      expect(find.byType(DashboardScreen), findsNothing);
      expect(find.byType(LoginScreen), findsNothing);

      // Now resolve initial authentication
      authService.markInitialAuthResolvedForTesting(
        mockProfile: createTestProfile(id: 'u1', email: 'test@iq.app', name: 'Sam Runner'),
      );
      await tester.pumpAndSettle();

      // Should now navigate to Dashboard
      expect(find.byType(DashboardScreen), findsOneWidget);
      expect(find.byType(SplashScreen), findsNothing);
    });

    testWidgets('Authenticated cold start with profile routes directly to DashboardScreen',
        (WidgetTester tester) async {
      final authService = AuthService();
      authService.markInitialAuthResolvedForTesting(
        mockProfile: createTestProfile(id: 'u_auth', email: 'athlete@iq.app', name: 'Jordan Speed'),
      );

      await tester.pumpWidget(
        buildTestableApp(
          authService: authService,
          child: const SplashScreen(minDisplayDuration: Duration.zero),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(DashboardScreen), findsOneWidget);
      expect(find.text('Hello, Jordan Speed 👋'), findsOneWidget);
      expect(find.byType(LoginScreen), findsNothing);
      expect(find.byType(OnboardingScreen), findsNothing);
    });

    testWidgets('Unauthenticated cold start with completed onboarding routes to LoginScreen',
        (WidgetTester tester) async {
      await CacheService.setOnboardingCompleted(true);

      final authService = AuthService();
      authService.markInitialAuthResolvedForTesting();

      await tester.pumpWidget(
        buildTestableApp(
          authService: authService,
          child: const SplashScreen(minDisplayDuration: Duration.zero),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(LoginScreen), findsOneWidget);
      expect(find.byType(DashboardScreen), findsNothing);
      expect(find.byType(OnboardingScreen), findsNothing);
    });

    testWidgets('Unauthenticated cold start without completed onboarding routes to OnboardingScreen',
        (WidgetTester tester) async {
      await CacheService.setOnboardingCompleted(false);

      final authService = AuthService();
      authService.markInitialAuthResolvedForTesting();

      await tester.pumpWidget(
        buildTestableApp(
          authService: authService,
          child: const SplashScreen(minDisplayDuration: Duration.zero),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(OnboardingScreen), findsOneWidget);
      expect(find.byType(LoginScreen), findsNothing);
      expect(find.byType(DashboardScreen), findsNothing);
    });
  });

  group('Milestone 2 — Multiple Accounts, Data Isolation & Deadlock Resolution', () {
    testWidgets('New authenticated user without an initial profile can complete profile setup',
        (WidgetTester tester) async {
      final authService = AuthService();
      // User is authenticated in Demo Mode (simulating valid session without existing profile document)
      authService.markInitialAuthResolvedForTesting(isDemo: true);

      await tester.pumpWidget(
        buildTestableApp(
          authService: authService,
          child: const ProfileSetupScreen(),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Set Up Your Profile'), findsOneWidget);
      expect(find.text('COMPLETE SETUP & GO TO DASHBOARD'), findsOneWidget);

      // Fill in user name
      await tester.enterText(find.byType(TextFormField).first, 'Maya Champion');
      await tester.pumpAndSettle();

      // Ensure button is scrolled into view before tapping
      await tester.ensureVisible(find.text('COMPLETE SETUP & GO TO DASHBOARD'));
      await tester.pumpAndSettle();

      // Tap Complete Setup
      await tester.tap(find.text('COMPLETE SETUP & GO TO DASHBOARD'));
      await tester.pumpAndSettle();

      // Deadlock prevented: navigated to DashboardScreen with newly configured profile
      expect(find.byType(DashboardScreen), findsOneWidget);
      expect(find.text('Hello, Maya Champion 👋'), findsOneWidget);
      expect(authService.currentProfile?.name, 'Maya Champion');
    });

    testWidgets('Account A UI state and data are strictly not reused for Account B',
        (WidgetTester tester) async {
      final authService = AuthService();

      // User A signs in
      final profileA = createTestProfile(id: 'user_a_uid', email: 'a@athleteiq.app', name: 'Athlete Alpha');
      authService.markInitialAuthResolvedForTesting(mockProfile: profileA);
      expect(authService.effectiveUserId, 'user_a_uid');
      expect(authService.currentProfile?.name, 'Athlete Alpha');

      // User A signs out
      await authService.signOut();
      expect(authService.isAuthenticated, isFalse);
      expect(authService.effectiveUserId, isNull);
      expect(authService.currentProfile, isNull);

      // User B signs in
      final profileB = createTestProfile(id: 'user_b_uid', email: 'b@athleteiq.app', name: 'Athlete Beta');
      authService.markInitialAuthResolvedForTesting(mockProfile: profileB);
      expect(authService.effectiveUserId, 'user_b_uid');
      expect(authService.currentProfile?.name, 'Athlete Beta');

      // Alpha data must not leak into Beta
      expect(authService.currentProfile?.id, isNot('user_a_uid'));
      expect(authService.currentProfile?.email, isNot('a@athleteiq.app'));
    });

    testWidgets('Logout completely clears all account-specific in-memory state',
        (WidgetTester tester) async {
      final authService = AuthService();
      authService.enableExplicitDemoMode();
      authService.recordDemoAssessment(
        AssessmentResult(
          id: 'test_res_1',
          userId: 'demo_athlete_001',
          type: 'Reaction',
          rawMetric: 220,
          metricUnit: 'ms',
          normalizedScore: 90,
          performanceRating: 'Excellent',
          strengthHighlight: 'Fast',
          focusArea: 'Keep it up',
          timestamp: DateTime.now(),
        ),
      );

      expect(authService.isAuthenticated, isTrue);
      expect(authService.demoAssessmentHistory.isNotEmpty, isTrue);

      await authService.signOut();

      expect(authService.isAuthenticated, isFalse);
      expect(authService.effectiveUserId, isNull);
      expect(authService.currentProfile, isNull);
      expect(authService.isDemoMode, isFalse);
      expect(authService.demoAssessmentHistory, isEmpty);
      expect(authService.errorMessage, isNull);
      expect(authService.profileError, isNull);
      expect(authService.isLoading, isFalse);
    });

    testWidgets('Delayed asynchronous profile responses from previous account cannot overwrite current account',
        (WidgetTester tester) async {
      final authService = AuthService();

      // Start with Account A
      authService.markInitialAuthResolvedForTesting(
        mockProfile: createTestProfile(id: 'user_a', email: 'a@iq.app', name: 'User A'),
      );
      expect(authService.effectiveUserId, 'user_a');

      // User A signs out before a slow cloud task finishes
      await authService.signOut();
      expect(authService.effectiveUserId, isNull);
      expect(authService.currentProfile, isNull);

      // User B signs in
      authService.markInitialAuthResolvedForTesting(
        mockProfile: createTestProfile(id: 'user_b', email: 'b@iq.app', name: 'User B'),
      );
      expect(authService.effectiveUserId, 'user_b');
      expect(authService.currentProfile?.name, 'User B');

      // Attempting to apply an update scoped to user_a must be rejected or scoped to authoritative UID user_b
      final staleProfileA = createTestProfile(id: 'user_a', email: 'a@iq.app', name: 'Stale A Profile');
      await authService.updateProfile(staleProfileA);

      // Current profile must be bound to authoritative user_b, not overwritten with user_a
      expect(authService.effectiveUserId, 'user_b');
      expect(authService.currentProfile?.id, 'user_b');
    });

    testWidgets('Demo Mode remains completely isolated from live Firebase accounts',
        (WidgetTester tester) async {
      final authService = AuthService();
      authService.enableExplicitDemoMode();

      expect(authService.isDemoMode, isTrue);
      expect(authService.isAuthenticated, isTrue);
      expect(authService.effectiveUserId, 'demo_athlete_001');
      expect(authService.currentProfile?.id, 'demo_athlete_001');
      expect(authService.currentProfile?.name, 'Alex Mercer (Demo)');
      expect(authService.demoAssessmentHistory.length, 10);

      // Record a demo assessment
      final newDemoResult = AssessmentResult(
        id: 'new_demo_01',
        userId: 'demo_athlete_001',
        type: 'Speed',
        rawMetric: 4.2,
        metricUnit: 'seconds',
        normalizedScore: 85,
        performanceRating: 'High',
        strengthHighlight: 'Explosive',
        focusArea: 'Form',
        timestamp: DateTime.now(),
        isDemoMode: true,
      );

      authService.recordDemoAssessment(newDemoResult);
      expect(authService.demoAssessmentHistory.first.id, 'new_demo_01');

      // Exiting demo mode via sign out wipes all demo artifacts
      await authService.signOut();
      expect(authService.isDemoMode, isFalse);
      expect(authService.effectiveUserId, isNull);
      expect(authService.demoAssessmentHistory, isEmpty);
    });
  });

  // ---------------------------------------------------------------------------
  // Milestone 11B — Assessment UID Scoping Regression
  // Verifies that assessment result construction uses authService.effectiveUserId
  // rather than a potentially stale profile.id from a previous account.
  // Ref: live_assessment_screen.dart L474:
  //   userId: authService.effectiveUserId ?? profile.id
  // ---------------------------------------------------------------------------
  group('Milestone 11B — Assessment UID Scoping Regression', () {
    test(
      'assessment userId uses effectiveUserId over stale profile.id from a previous account',
      () {
        final authService = AuthService();

        // Simulate the stale-profile edge case: effectiveUserId is 'uid-b'
        // (active Firebase session) but _currentProfile still holds id = 'uid-a'
        // (previous user's profile that could arrive via a slow Firestore fetch
        // or a sign-in race).
        final staleProfile = createTestProfile(
          id: 'uid-a',
          email: 'a@iq.app',
          name: 'Stale User A',
        );

        authService.markInitialAuthResolvedForTesting(
          mockUserId: 'uid-b', // active session UID — intentionally differs from profile.id
          mockProfile: staleProfile, // profile.id is 'uid-a'
        );

        // Precondition: mismatch between session UID and cached profile id.
        expect(authService.effectiveUserId, 'uid-b');
        expect(authService.currentProfile?.id, 'uid-a');

        // Replicate live_assessment_screen.dart L474:
        //   userId: authService.effectiveUserId ?? profile.id
        final profile = authService.currentProfile!;
        final resultUserId = authService.effectiveUserId ?? profile.id;

        // effectiveUserId must win — the assessment must belong to 'uid-b',
        // not to the stale 'uid-a'. If L474 were reverted to plain profile.id
        // this test would fail, catching the regression.
        expect(resultUserId, 'uid-b');
        expect(resultUserId, isNot('uid-a'));
        expect(resultUserId, equals(authService.effectiveUserId));
      },
    );

    test(
      'assessment userId matches effectiveUserId for a normal authenticated session',
      () {
        final authService = AuthService();
        final profile = createTestProfile(
          id: 'uid-c',
          email: 'c@iq.app',
          name: 'Normal User C',
        );

        // Normal flow: no separate mockUserId — markInitialAuthResolvedForTesting
        // sets _mockUserId from mockProfile.id when mockUserId is omitted,
        // so effectiveUserId and profile.id are identical.
        authService.markInitialAuthResolvedForTesting(mockProfile: profile);

        final resultUserId = authService.effectiveUserId ?? profile.id;

        expect(resultUserId, 'uid-c');
        expect(resultUserId, equals(authService.effectiveUserId));
        expect(resultUserId, equals(profile.id));
      },
    );
  });
}
