import 'dart:async';
import 'dart:io';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:valey/core/backup/backup_service.dart';
import 'package:valey/core/backup/backup_storage.dart';
import 'package:valey/core/security/vault_security_manager.dart';
import 'package:valey/data/database/database_helper.dart';
import 'support/fakes.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  late Directory dir;
  late DatabaseHelper db;
  late VaultSecurityManager vault;
  late int runs;
  late Future<DateTime> Function() job;
  late bool online;
  late DateTime fakeNow;
  final services = <BackupService>[];

  const short = Duration(milliseconds: 40);

  BackupService makeService({DatabaseHelper? database}) {
    final s = BackupService(
      db: database ?? db,
      vault: vault,
      runner: () => job(),
      networkOk: (wifiOnly) async => online,
      now: () => fakeNow,
      debounce: short,
      retryAfter: const Duration(milliseconds: 90),
    );
    services.add(s);
    return s;
  }

  Future<void> pause([int ms = 160]) => Future<void>.delayed(Duration(milliseconds: ms));

  /// A slow machine can still be saving the result when [pause] ends.
  Future<void> finished(BackupService s) async {
    final deadline = DateTime.now().add(const Duration(seconds: 5));
    while (s.status.value.state == BackupState.running && DateTime.now().isBefore(deadline)) {
      await pause(10);
    }
  }

  setUp(() async {
    FlutterSecureStorage.setMockInitialValues({});
    vault = VaultSecurityManager.forTesting(
      storage: const FlutterSecureStorage(),
      biometricStore: FakeBiometricKeyStore(),
      newVaultIterations: 1000,
    );
    await vault.setupVault('correct horse battery');
    dir = await Directory.systemTemp.createTemp('valey_svc_');
    db = DatabaseHelper.forTesting(path: p.join(dir.path, 'v.db'));
    runs = 0;
    online = true;
    fakeNow = DateTime.utc(2026, 11, 27, 12);
    job = () async {
      runs++;
      return fakeNow;
    };
  });

  tearDown(() async {
    for (final s in services) {
      s.dispose();
    }
    services.clear();
    await db.close();
    try {
      await dir.delete(recursive: true);
    } catch (_) {}
  });

  test('does nothing while backups are off', () async {
    final s = makeService();
    await s.init();
    s.markChanged();
    await pause();
    expect(runs, 0);
    expect(s.status.value.state, BackupState.off);
  });

  test('a burst of changes becomes one backup', () async {
    final s = makeService();
    await s.init();
    await s.setEnabled(true, account: 'me@example.com');
    for (var i = 0; i < 6; i++) {
      s.markChanged();
      await pause(10);
    }
    await pause();
    await finished(s);
    expect(runs, 1);
    expect(s.hasSuccessfulBackup, isTrue);
    expect(s.status.value.state, BackupState.idle);
    expect(s.status.value.account, 'me@example.com');
  });

  test('settings and the last backup time survive restarting the app', () async {
    final s = makeService();
    await s.init();
    await s.setEnabled(true, account: 'me@example.com');
    await s.setWifiOnly(false);
    s.markChanged();
    await pause();

    final again = makeService();
    await again.init();
    expect(again.enabled, isTrue);
    expect(again.wifiOnly, isFalse);
    expect(again.lastSuccess, fakeNow);
    expect(again.isDue, isFalse);
  });

  test('while the vault is locked, changes wait and are sent after the next unlock', () async {
    final s = makeService();
    await s.init();
    await s.setEnabled(true);
    vault.lock();
    s.markChanged();
    await pause();
    expect(runs, 0);
    expect(s.isDue, isTrue);

    await vault.unlockWithPasscode('correct horse battery');
    await s.onUnlocked();
    expect(runs, 1);
  });

  test('a backup is due again after a day, but not before', () async {
    final s = makeService();
    await s.init();
    await s.setEnabled(true);
    await s.backupNow();
    expect(s.isDue, isFalse);

    fakeNow = fakeNow.add(const Duration(hours: 23));
    await s.onUnlocked();
    expect(runs, 1);

    fakeNow = fakeNow.add(const Duration(hours: 2));
    await s.onUnlocked();
    expect(runs, 2);
  });

  test('on Wi-Fi-only, nothing is sent off Wi-Fi, and it goes through once Wi-Fi is back', () async {
    final s = makeService();
    await s.init();
    await s.setEnabled(true);
    online = false;
    s.markChanged();
    await pause(100);
    expect(runs, 0);

    online = true;
    await pause(200); // the retry timer fires
    expect(runs, 1);
  });

  test('"Back up now" ignores the Wi-Fi rule', () async {
    final s = makeService();
    await s.init();
    await s.setEnabled(true);
    online = false;
    await s.backupNow();
    expect(runs, 1);
  });

  test('a failure is shown, then retried and cleared', () async {
    final s = makeService();
    await s.init();
    await s.setEnabled(true);
    var first = true;
    job = () async {
      runs++;
      if (first) {
        first = false;
        throw const BackupException('No internet connection.');
      }
      return fakeNow;
    };
    s.markChanged();
    await pause(100);
    expect(s.status.value.state, BackupState.failed);
    expect(s.status.value.lastError, 'No internet connection.');

    await pause(200);
    expect(runs, 2);
    expect(s.status.value.state, BackupState.idle);
    expect(s.status.value.lastError, isNull);
  });

  test('a sign-in problem is flagged and not retried blindly', () async {
    final s = makeService();
    await s.init();
    await s.setEnabled(true);
    job = () async {
      runs++;
      throw const BackupException('Sign in again.', needsSignIn: true);
    };
    s.markChanged();
    await pause(100);
    expect(s.status.value.needsSignIn, isTrue);
    await pause(250);
    expect(runs, 1, reason: 'no automatic retries until the user signs in');
  });

  test('changes made during an upload trigger another one', () async {
    final s = makeService();
    await s.init();
    await s.setEnabled(true);
    final gate = Completer<void>();
    job = () async {
      runs++;
      if (runs == 1) await gate.future;
      return fakeNow;
    };
    s.markChanged();
    await pause(80); // the first upload is now in progress
    s.markChanged();
    gate.complete();
    await pause(250);
    expect(runs, 2);
  });

  test('warns when no backup has worked for 3 days', () async {
    final s = makeService();
    await s.init();
    await s.setEnabled(true);
    await s.backupNow();
    expect(s.status.value.stale, isFalse);

    fakeNow = fakeNow.add(const Duration(days: 4));
    job = () async => throw const BackupException('No internet connection.');
    await s.backupNow();
    expect(s.status.value.stale, isTrue);
    expect(s.status.value.lastSuccess, isNotNull);
  });

  test('after restoring on a new phone, backups continue to the same account', () async {
    final s = makeService();
    await s.init();
    await s.continueAfterRestore(account: 'me@example.com', backupTime: fakeNow);
    expect(s.enabled, isTrue);
    expect(s.hasSuccessfulBackup, isTrue);
    expect(s.status.value.account, 'me@example.com');
  });
}
