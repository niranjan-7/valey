import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:valey/core/security/vault_security_manager.dart';
import 'package:valey/features/onboarding/screens/unlock_screen.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const goodPass = 'correct horse battery';

  setUp(() async {
    FlutterSecureStorage.setMockInitialValues({});
    final vault = VaultSecurityManager.instance;
    vault.newVaultIterations = 1000;
    vault.lock();
    await vault.setupVault(goodPass);
    vault.lock();
  });

  tearDown(() => VaultSecurityManager.instance.lock());

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> tryPasscode(WidgetTester tester, String text) async {
    await tester.enterText(find.byType(TextField), text);
    await tester.pump();
    await tester.tap(find.text('Unlock Vault'));
    await settle(tester);
  }

  testWidgets('a wrong passcode says how many tries are left before a wait', (tester) async {
    await tester.pumpWidget(MaterialApp(home: UnlockScreen(onUnlocked: () {})));
    await settle(tester);

    await tryPasscode(tester, 'not the passcode');
    expect(find.textContaining('Incorrect passcode. 4 tries left before a 1 h 00 min wait.'), findsOneWidget);

    await tryPasscode(tester, 'still not the passcode');
    expect(find.textContaining('3 tries left'), findsOneWidget);
  });

  testWidgets('after 5 wrong passcodes a countdown shows and the button is disabled', (tester) async {
    await tester.pumpWidget(MaterialApp(home: UnlockScreen(onUnlocked: () {})));
    await settle(tester);

    for (var i = 0; i < 5; i++) {
      await tryPasscode(tester, 'wrong attempt number $i');
    }

    expect(find.textContaining('Passcode locked for'), findsOneWidget);
    expect(find.textContaining('Too many wrong tries'), findsOneWidget);
    final button = tester.widget<ElevatedButton>(find.widgetWithText(ElevatedButton, 'Unlock Vault'));
    expect(button.onPressed, isNull, reason: 'no more passcode tries during the wait');
    expect(tester.widget<TextField>(find.byType(TextField)).enabled, isFalse);
    expect(find.text('Forgot passcode?'), findsOneWidget, reason: 'the recovery code is still available');
  });

  testWidgets('the right passcode unlocks and calls back', (tester) async {
    var unlocked = false;
    await tester.pumpWidget(MaterialApp(home: UnlockScreen(onUnlocked: () => unlocked = true)));
    await settle(tester);

    await tryPasscode(tester, goodPass);
    await tester.pump(const Duration(seconds: 1));
    expect(unlocked, isTrue);
  });
}
