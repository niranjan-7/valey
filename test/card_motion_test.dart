import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:valey/core/motion/security_motion_widgets.dart';
import 'package:valey/core/motion/valey_motion_widgets.dart';
import 'package:valey/core/security/clipboard_butler.dart';
import 'package:valey/data/models/card_item.dart';
import 'package:valey/features/cards/widgets/valey_card_mesh_view.dart';
import 'package:valey/features/cards/widgets/valey_card_stack.dart';
import 'package:valey/features/onboarding/screens/onboarding_country_screen.dart';
import 'package:valey/features/onboarding/widgets/vault_lock_dial.dart';

void main() {
  CardItem buildSampleCard() {
    return CardItem(
      cardLabel: 'HDFC Infinia Metal',
      cardType: CardType.credit,
      network: CardNetwork.visa,
      cardNumber: '4532751289349123',
      cardholderName: 'Priya Sharma',
      expiryMonth: 11,
      expiryYear: 29,
      cvv: '842',
      atmPin: '4921',
      isLifetimeFree: true,
      primaryColor: 0xFF090D16,
      accentColor: 0xFF3B82F6,
    );
  }

  group('Phase M1: Tactile 3D Card & Flip Tests', () {
    testWidgets('Renders front face and flips smoothly to reveal back CVV layout', (
      tester,
    ) async {
      final card = buildSampleCard();
      bool revealed = false;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: StatefulBuilder(
                builder: (context, setState) {
                  return ValeyCardMeshView(
                    card: card,
                    flippable: true,
                    enableTilt: true,
                    isCvvRevealed: revealed,
                    onRevealCvvRequested: () => setState(() => revealed = true),
                  );
                },
              ),
            ),
          ),
        ),
      );

      expect(find.text('HDFC INFINIA METAL'), findsOneWidget);
      expect(find.text('LIFETIME FREE'), findsOneWidget);
      expect(find.text('VALEY ZERO-KNOWLEDGE VAULT'), findsNothing);

      // Tap card to flip to back face
      await tester.tap(find.byType(ValeyCardMeshView));
      await tester.pumpAndSettle();

      expect(find.text('VALEY ZERO-KNOWLEDGE VAULT'), findsOneWidget);
      expect(find.text('•••'), findsOneWidget);
      expect(find.text('842'), findsNothing);

      // Tap masked CVV pill to trigger callback and let cipher reveal settle
      await tester.tap(find.text('•••'));
      await tester.pumpAndSettle();
      expect(find.text('842'), findsOneWidget);
    });

    testWidgets('Handles pointer drag parallax and respects disableAnimations', (
      tester,
    ) async {
      final card = buildSampleCard();

      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: MaterialApp(
            home: Scaffold(
              body: Center(
                child: ValeyCardMeshView(
                  card: card,
                  flippable: true,
                  enableTilt: true,
                ),
              ),
            ),
          ),
        ),
      );

      final cardFinder = find.byType(ValeyCardMeshView);
      await tester.drag(cardFinder, const Offset(40, -20));
      await tester.pumpAndSettle();

      // Immediate snap flip when disableAnimations is true
      await tester.tap(cardFinder);
      await tester.pump();
      expect(find.text('VALEY ZERO-KNOWLEDGE VAULT'), findsOneWidget);
    });
  });

  group('Phase M2: Wallet Card Stack & Choreography Tests', () {
    testWidgets('ValeyCardStack fans, selects cards, and shows stacked last-4 digits', (
      tester,
    ) async {
      final card1 = buildSampleCard();
      final card2 = CardItem(
        cardLabel: 'Chase Sapphire Reserve',
        cardType: CardType.credit,
        network: CardNetwork.visa,
        cardNumber: '4111222233334418',
        cardholderName: 'Priya Sharma',
        expiryMonth: 08,
        expiryYear: 30,
        cvv: '911',
        primaryColor: 0xFF0A2540,
        accentColor: 0xFF38BDF8,
      );

      CardItem? selectedCard;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ValeyCardStack(
              cards: [card1, card2],
              onCardSelected: (c) => selectedCard = c,
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.text('HDFC INFINIA METAL'), findsOneWidget);
      expect(find.text('CHASE SAPPHIRE RESERVE'), findsOneWidget);
      expect(find.text('•• 9123'), findsOneWidget);
      expect(find.text('Fan Deck (2 Cards)'), findsOneWidget);

      // Fan the deck open
      await tester.tap(find.text('Fan Deck (2 Cards)'));
      await tester.pumpAndSettle();
      expect(find.text('Collapse Deck'), findsOneWidget);

      // Select top stacked card by tapping its exposed header title
      await tester.tap(find.text('HDFC INFINIA METAL'));
      await tester.pumpAndSettle();
      expect(selectedCard?.id, equals(card1.id));
    });

    testWidgets('ValeyFilterPill and ValeyStaggeredReveal work with disableAnimations', (
      tester,
    ) async {
      bool selected = false;

      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: MaterialApp(
            home: Scaffold(
              body: ValeyStaggeredReveal(
                index: 3,
                child: ValeyFilterPill(
                  label: '💎 Lifetime Free',
                  isSelected: false,
                  onTap: () => selected = true,
                ),
              ),
            ),
          ),
        ),
      );

      expect(find.text('💎 Lifetime Free'), findsOneWidget);
      await tester.tap(find.text('💎 Lifetime Free'));
      expect(selected, isTrue);
    });
  });

  group('Phase M3: Cryptographic Security Micro-Animations Tests', () {
    testWidgets('VaultLockDial transitions through locked, error, and unlocked states', (
      tester,
    ) async {
      VaultDialState dialState = VaultDialState.locked;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: StatefulBuilder(
                builder: (context, setState) {
                  return Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      VaultLockDial(state: dialState),
                      TextButton(
                        onPressed: () =>
                            setState(() => dialState = VaultDialState.error),
                        child: const Text('Trigger Error'),
                      ),
                      TextButton(
                        onPressed: () =>
                            setState(() => dialState = VaultDialState.unlocked),
                        child: const Text('Trigger Unlock'),
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      );

      expect(find.byIcon(Icons.shield_outlined), findsOneWidget);

      await tester.tap(find.text('Trigger Error'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 220));
      expect(find.byIcon(Icons.gpp_bad_rounded), findsOneWidget);

      await tester.tap(find.text('Trigger Unlock'));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.verified_user_rounded), findsOneWidget);
    });

    testWidgets('OnboardingCountryScreen morphs smoothly between Region and Passcode steps', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: OnboardingCountryScreen(onComplete: () {}),
        ),
      );

      await tester.pumpAndSettle();
      expect(find.text('Select Your Primary Region'), findsOneWidget);

      await tester.tap(find.text('Continue to Passcode'));
      await tester.pumpAndSettle();
      expect(find.text('Create Master Passcode'), findsOneWidget);

      await tester.tap(find.text('Back'));
      await tester.pumpAndSettle();
      expect(find.text('Select Your Primary Region'), findsOneWidget);
    });

    testWidgets(
      'CipherRevealText decodes and re-masks, and ClipboardCountdownBanner tracks wipe',
      timeout: const Timeout(Duration(seconds: 15)),
      (tester) async {
        String? mockClipboard;
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          if (call.method == 'Clipboard.setData') {
            mockClipboard =
                (call.arguments as Map<dynamic, dynamic>?)?['text'] as String?;
            return null;
          }
          if (call.method == 'Clipboard.getData') {
            return <String, dynamic>{'text': mockClipboard};
          }
          return null;
        });
        addTearDown(() async {
          await ClipboardButler.instance.clearIfUnchanged();
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
              .setMockMethodCallHandler(SystemChannels.platform, null);
        });

        bool revealed = false;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                const ClipboardCountdownBanner(),
                StatefulBuilder(
                  builder: (context, setState) {
                    return TextButton(
                      onPressed: () => setState(() => revealed = !revealed),
                      child: CipherRevealText(
                        text: '842',
                        maskedText: '•••',
                        revealed: revealed,
                      ),
                    );
                  },
                ),
              ],
            ),
          ),
        ),
      );

      expect(find.text('•••'), findsOneWidget);

      await tester.tap(find.text('•••'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      // Midway through 260ms decode, final digit settles after full animation
      await tester.pumpAndSettle();
      expect(find.text('842'), findsOneWidget);

      await tester.tap(find.text('842'));
      await tester.pump();
      expect(find.text('•••'), findsOneWidget);

      await ClipboardButler.instance.copySensitive(
        text: '4532751289349123',
        label: 'Card Number',
        timeoutSeconds: 30,
      );
      await tester.pump();
      // Let AnimatedSize expand cleanly (220ms) before hitting Wipe Now
      await tester.pump(const Duration(milliseconds: 250));
      expect(mockClipboard, equals('4532751289349123'));
      expect(find.text('Card Number copied to clipboard'), findsOneWidget);
      expect(find.text('Wipe Now'), findsOneWidget);

      await tester.tap(find.text('Wipe Now'));
      await tester.pumpAndSettle();
      expect(find.text('Card Number copied to clipboard'), findsNothing);
      expect(mockClipboard, isEmpty);
    });
  });
}
