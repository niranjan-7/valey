import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:valey/core/backup/google_drive_auth.dart';
import 'package:valey/features/backup/screens/backup_offer_screen.dart';
import 'package:valey/features/backup/screens/backup_settings_screen.dart';
import 'package:valey/features/backup/screens/restore_from_drive_screen.dart';

/// These run without a Google client ID, like any build that hasn't been set up.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('this test build has no Google client ID', () {
    expect(GoogleDriveAuth.isConfigured, isFalse);
  });

  testWidgets('Backup settings says Google backup is coming next release, and can\'t be switched on', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: BackupSettingsScreen()));
    await tester.pump();

    expect(find.textContaining('coming in the next release'), findsOneWidget);
    final toggle = tester.widget<SwitchListTile>(find.widgetWithText(SwitchListTile, 'Back up to Google Drive'));
    expect(toggle.onChanged, isNull);
    expect(find.text('Back up now'), findsNothing);
    expect(find.textContaining('Restore from Google Drive'), findsOneWidget); // the how-to-restore note
  });

  testWidgets('Restore from Drive says it isn\'t available instead of showing a broken button', (tester) async {
    await tester.pumpWidget(MaterialApp(home: RestoreFromDriveScreen(onRestored: () {})));
    await tester.pump();

    expect(find.textContaining('coming in the next release'), findsOneWidget);
    expect(find.text('Sign in with Google'), findsNothing);
  });

  testWidgets('The setup offer can be skipped', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const BackupOfferScreen())),
            child: const Text('open'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('Back up to Google Drive?'), findsOneWidget);

    await tester.tap(find.text('Not now'));
    await tester.pumpAndSettle();
    expect(find.text('Back up to Google Drive?'), findsNothing);
  });
}
