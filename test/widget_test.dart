import 'package:flutter_test/flutter_test.dart';
import 'package:athlete_iq/main.dart';

void main() {
  testWidgets('AthleteIQ app smoke test', (WidgetTester tester) async {
    await tester.pumpWidget(const AthleteIQApp());
    expect(find.byType(AthleteIQApp), findsOneWidget);

    // Pump timer for splash screen animation and navigation
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
  });
}
