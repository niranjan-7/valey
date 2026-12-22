import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:valey/features/cards/widgets/swipe_action_row.dart';

void main() {
  Widget harness({required VoidCallback onPin, required List<String> taps, required ValueChanged<bool> onOpen, bool open = false}) {
    return MaterialApp(
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: 360,
            height: 200,
            child: SwipeActionRow(
              rightLabel: 'Pin',
              rightIcon: Icons.push_pin_outlined,
              onSwipeRight: onPin,
              isOpen: open,
              onOpenChanged: onOpen,
              trayActions: [
                SwipeTrayAction(icon: Icons.copy, label: 'Number', onTap: () => taps.add('number')),
                SwipeTrayAction(icon: Icons.lock, label: 'CVV', onTap: () => taps.add('cvv')),
                SwipeTrayAction(icon: Icons.call, label: 'Call', onTap: () => taps.add('call')),
              ],
              child: Container(key: const Key('card'), color: Colors.blue, width: 360, height: 200),
            ),
          ),
        ),
      ),
    );
  }

  testWidgets('a long swipe right fires the pin action and springs back', (tester) async {
    var pinned = 0;
    await tester.pumpWidget(harness(onPin: () => pinned++, taps: [], onOpen: (_) {}));
    await tester.drag(find.byKey(const Key('card')), const Offset(200, 0));
    await tester.pumpAndSettle();
    expect(pinned, 1);
    expect(tester.getTopLeft(find.byKey(const Key('card'))).dx, closeTo(tester.getTopLeft(find.byType(SizedBox).first).dx, 40));
  });

  testWidgets('a short swipe right does nothing', (tester) async {
    var pinned = 0;
    await tester.pumpWidget(harness(onPin: () => pinned++, taps: [], onOpen: (_) {}));
    await tester.drag(find.byKey(const Key('card')), const Offset(40, 0));
    await tester.pumpAndSettle();
    expect(pinned, 0);
  });

  testWidgets('swiping left reveals the tray, and a tray button runs its action', (tester) async {
    final taps = <String>[];
    bool? opened;
    await tester.pumpWidget(harness(onPin: () {}, taps: taps, onOpen: (o) => opened = o));
    await tester.drag(find.byKey(const Key('card')), const Offset(-200, 0));
    await tester.pumpAndSettle();
    expect(opened, isTrue);
    expect(find.text('CVV'), findsOneWidget);
    await tester.tap(find.text('CVV'));
    await tester.pumpAndSettle();
    expect(taps, ['cvv']);
    expect(opened, isFalse, reason: 'the tray closes after an action');
  });
}
