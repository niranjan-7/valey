import 'package:flutter_test/flutter_test.dart';
import 'package:valey/main.dart';

void main() {
  testWidgets('ValeyApp launches smoke test', (WidgetTester tester) async {
    await tester.pumpWidget(const ValeyApp());
    // Initial frame renders loading / onboarding screen
    expect(find.byType(ValeyApp), findsOneWidget);
  });
}
