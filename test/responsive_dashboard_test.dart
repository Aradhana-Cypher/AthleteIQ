import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:athlete_iq/core/services/auth_service.dart';
import 'package:athlete_iq/features/dashboard/dashboard_screen.dart';
import 'package:athlete_iq/shared/widgets/custom_button.dart';

void main() {
  Widget buildTestableDashboard({
    required AuthService authService,
    required Size screenSize,
  }) {
    return MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(
          size: screenSize,
          padding: const EdgeInsets.only(top: 24, bottom: 16),
        ),
        child: ChangeNotifierProvider<AuthService>.value(
          value: authService,
          child: const DashboardScreen(),
        ),
      ),
    );
  }

  group('DashboardScreen Responsive Layout Tests', () {
    testWidgets(
        'fits without overflow on standard 360dp width screen with default profile',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final authService = AuthService();
      authService.enableExplicitDemoMode();

      await tester.pumpWidget(
        buildTestableDashboard(
          authService: authService,
          screenSize: const Size(360, 800),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull,
          reason: 'No overflow should occur on 360dp screen');
      expect(find.text('ASSESS NOW'), findsOneWidget);
      expect(find.text('ASK AI COACH'), findsOneWidget);
      expect(find.byType(BottomNavigationBar), findsOneWidget);
    });

    testWidgets(
        'fits without overflow on narrow 320dp width screen with very long athlete name',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final authService = AuthService();
      authService.enableExplicitDemoMode();

      // Set an extra-long athlete name to test header row responsiveness
      await authService.updateProfile(
        authService.currentProfile!.copyWith(
          name: 'Maximilian Bartholomew Montgomery III',
          preferredSport: 'Track and Field Athletics Decathlon',
          fitnessLevel: 'Advanced Elite Competitor',
        ),
      );

      await tester.pumpWidget(
        buildTestableDashboard(
          authService: authService,
          screenSize: const Size(320, 640),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull,
          reason: 'No overflow should occur even with long name on 320dp screen');
      expect(find.text('ASSESS NOW'), findsOneWidget);
      expect(find.text('ASK AI COACH'), findsOneWidget);
    });

    testWidgets('CTA buttons are interactive and switch tabs correctly',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final authService = AuthService();
      authService.enableExplicitDemoMode();

      await tester.pumpWidget(
        buildTestableDashboard(
          authService: authService,
          screenSize: const Size(360, 800),
        ),
      );
      await tester.pumpAndSettle();

      // Tap ASSESS NOW button
      await tester.ensureVisible(find.text('ASSESS NOW'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('ASSESS NOW'));
      await tester.pumpAndSettle();

      final bottomNav =
          tester.widget<BottomNavigationBar>(find.byType(BottomNavigationBar));
      expect(bottomNav.currentIndex, 1,
          reason: 'Assess tab index should be selected');

      // Switch back to Home tab
      await tester.tap(find.text('Home'));
      await tester.pumpAndSettle();

      // Tap ASK AI COACH button
      await tester.ensureVisible(find.text('ASK AI COACH'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('ASK AI COACH'));
      await tester.pumpAndSettle();

      final bottomNavAfter =
          tester.widget<BottomNavigationBar>(find.byType(BottomNavigationBar));
      expect(bottomNavAfter.currentIndex, 4,
          reason: 'AI Coach tab index should be selected');
    });

    testWidgets(
        'CustomButton does not overflow inside a tightly constrained 130px container',
        (WidgetTester tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 130,
                child: CustomButton(
                  text: 'ASK AI COACH',
                  icon: Icons.smart_toy_rounded,
                  isOutlined: true,
                  fontSize: 13,
                  iconSize: 18,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
                  onPressed: () {},
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull,
          reason: 'CustomButton should scale down smoothly in narrow container');
      expect(find.text('ASK AI COACH'), findsOneWidget);
    });
  });
}
