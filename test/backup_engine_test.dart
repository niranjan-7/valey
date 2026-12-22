import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:uuid/uuid.dart';
import 'package:valey/core/backup/backup_codec.dart';
import 'package:valey/core/backup/backup_file.dart' as bf;
import 'package:valey/core/backup/backup_engine.dart';
import 'package:valey/core/backup/backup_storage.dart';
import 'package:valey/core/security/vault_security_manager.dart';
import 'package:valey/data/database/database_helper.dart';
import 'package:valey/data/database/document_store.dart';
import 'package:valey/data/models/bank_account.dart';
import 'package:valey/data/models/card_item.dart';
import 'package:valey/data/models/institution.dart';
import 'package:valey/data/models/netbanking_credential.dart';
import 'package:valey/data/models/vault_document.dart';
import 'support/fakes.dart';

/// One "phone": its own database and document folder. The vault key store is
/// shared (it's a singleton), so [newPhone] resets it to simulate a fresh install.
class Phone {
  Phone(this.db, this.docs, this.dir);
  final DatabaseHelper db;
  final DocumentStore docs;
  final Directory dir;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  const goodPass = 'correct horse battery';
  final vault = VaultSecurityManager.instance;
  late MemoryBackupStorage cloud;
  late Phone phone;
  final tempDirs = <Directory>[];
  var tick = 0;

  /// A factory-fresh phone: empty secure storage, database and documents.
  Future<Phone> newPhone() async {
    vault.lock();
    FlutterSecureStorage.setMockInitialValues({});
    vault.newVaultIterations = 1000;
    final dir = await Directory.systemTemp.createTemp('valey_phone_');
    tempDirs.add(dir);
    return Phone(DatabaseHelper.forTesting(path: p.join(dir.path, 'vault.db')), DocumentStore.forTesting(dir), dir);
  }

  BackupEngine engineFor(Phone p) => BackupEngine(
        storage: cloud,
        vault: vault,
        db: p.db,
        docs: p.docs,
        now: () => DateTime.utc(2026, 11, 27, 10).add(Duration(minutes: tick++)),
      );

  CardItem card(String label, {String? institutionId}) => CardItem(
        cardLabel: label,
        institutionId: institutionId,
        cardNumber: '4111111111111111',
        cardholderName: 'TEST USER',
        expiryMonth: 12,
        expiryYear: 2030,
        cvv: '123',
        atmPin: '9876',
      );

  /// Saves a document the way `DocumentStore.saveDocument` does, on [p].
  Future<String> addDocument(Phone ph, String parentId, Uint8List raw) async {
    final file = '${const Uuid().v4()}.enc';
    expect(BackupCodec.isSafeDocumentFile(file), isTrue, reason: file);
    await ph.docs.writeEncryptedFile(file, await vault.encryptBytes(raw));
    await ph.db.upsertDocument(VaultDocument(
      parentType: 'card',
      parentId: parentId,
      title: 'proof.pdf',
      category: DocumentCategory.ltfProof,
      mimeType: 'application/pdf',
      fileSizeBytes: raw.length,
      encryptedFilePath: file,
    ));
    return file;
  }

  setUp(() async {
    cloud = MemoryBackupStorage();
    tick = 0;
    phone = await newPhone();
  });

  tearDownAll(() async {
    for (final d in tempDirs) {
      try {
        await d.delete(recursive: true);
      } catch (_) {}
    }
  });

  /// Phone A with a bank, an account, a login, a card and a document.
  Future<({String cardId, String file, Uint8List raw, String phrase})> fillPhone(Phone p) async {
    final recovery = await vault.setupVault(goodPass);
    final bank = Institution(name: 'Secret Bank Ltd');
    await p.db.upsertInstitution(bank);
    await p.db.upsertBankAccount(BankAccount(institutionId: bank.id, accountLabel: 'Salary', accountNumber: '9988776655'));
    await p.db.upsertNetbankingCredential(NetbankingCredential(institutionId: bank.id, username: 'user1', password: 'hunter22'));
    final c = card('Regalia Gold', institutionId: bank.id);
    await p.db.upsertCard(c);
    final raw = Uint8List.fromList(List.generate(500, (i) => i % 251));
    final file = await addDocument(p, c.id, raw);
    return (cardId: c.id, file: file, raw: raw, phrase: recovery.phrase);
  }

  group('backing up', () {
    test('needs an unlocked vault', () async {
      await fillPhone(phone);
      vault.lock();
      await expectLater(engineFor(phone).backupNow(), throwsA(isA<BackupException>()));
      expect(cloud.objects, isEmpty);
    });

    test('uploads the documents once and a manifest each time', () async {
      await fillPhone(phone);
      final engine = engineFor(phone);
      await engine.backupNow();
      expect(cloud.documentNames, hasLength(1));
      expect(cloud.manifestNames, hasLength(1));
      final putsAfterFirst = cloud.puts;

      await engine.backupNow();
      expect(cloud.documentNames, hasLength(1), reason: 'documents never change, so they are not re-uploaded');
      expect(cloud.puts, putsAfterFirst + 1, reason: 'only a new manifest');
      expect(cloud.manifestNames, hasLength(2));
    });

    test('nothing readable is stored in the clear', () async {
      await fillPhone(phone);
      await engineFor(phone).backupNow();
      final everything = cloud.objects.values.map((b) => latin1.decode(b)).join('\n');
      for (final secret in ['Secret Bank', 'Regalia', '4111', '9988776655', 'hunter22', 'user1', '9876', 'TEST USER', 'Salary']) {
        expect(everything, isNot(contains(secret)), reason: secret);
      }
    });

    test('only shows counts and a date before the passcode is entered', () async {
      await fillPhone(phone);
      await engineFor(phone).backupNow();
      final header = (await engineFor(phone).latestBackup())!;
      expect(header.cardCount, 1);
      expect(header.counts['institutions'], 1);
      expect(header.documentFiles, hasLength(1));
      expect(header.createdAt.year, 2026);
    });

    test('keeps the newest 7 versions and removes documents nothing uses any more', () async {
      final info = await fillPhone(phone);
      final engine = engineFor(phone);
      await engine.backupNow();
      final firstDoc = BackupCodec.documentObject(info.file);
      expect(cloud.documentNames, [firstDoc]);

      // Delete the document and the card, then keep backing up.
      await phone.db.deleteCard(info.cardId);
      for (final d in await phone.db.getDocumentsForParent(info.cardId)) {
        await phone.db.deleteDocument(d.id);
      }
      for (var i = 0; i < 5; i++) {
        await engine.backupNow();
      }
      expect(cloud.manifestNames, hasLength(6));
      expect(cloud.documentNames, [firstDoc], reason: 'the oldest versions still refer to it');

      await engine.backupNow();
      await engine.backupNow(); // 8th: the first version is dropped
      expect(cloud.manifestNames, hasLength(BackupCodec.keepVersions));
      expect(cloud.documentNames, isEmpty, reason: 'no kept version refers to it any more');
    });

    test('a failed upload leaves the earlier backups untouched and is reported', () async {
      await fillPhone(phone);
      final engine = engineFor(phone);
      await engine.backupNow();
      final before = cloud.manifestNames;

      cloud.failNextWith = const BackupException('No connection.');
      await expectLater(engine.backupNow(), throwsA(isA<BackupException>()));
      expect(cloud.manifestNames, before);
    });
  });

  group('restoring on a new phone', () {
    Future<BackupHeader> backUpAndSwitchPhones() async {
      final info = await fillPhone(phone);
      await engineFor(phone).backupNow();
      phone = await newPhone();
      expect(await vault.isVaultInitialized(), isFalse);
      lastInfo = info;
      return (await engineFor(phone).latestBackup())!;
    }

    test('the passcode brings back everything, readable, with documents', () async {
      final header = await backUpAndSwitchPhones();
      final summary = await engineFor(phone).restoreOnNewPhone(header, passcode: goodPass);

      expect(summary.cards, 1);
      expect(summary.bankHouses, 1);
      expect(summary.documents, 1);
      expect(summary.missingDocuments, 0);

      expect(vault.isUnlocked, isTrue);
      expect(await vault.isVaultInitialized(), isTrue);
      final restoredCard = (await phone.db.getAllCards()).single;
      expect(restoredCard.cardLabel, 'Regalia Gold');
      expect(restoredCard.cardNumber, '4111111111111111');
      expect(restoredCard.cvv, '123');
      expect((await phone.db.getAllCredentials()).single.password, 'hunter22');
      expect((await phone.db.getAllAccounts()).single.accountNumber, '9988776655');

      final doc = (await phone.db.getAllDocuments()).single;
      final plain = await vault.decryptBytes(await phone.docs.readEncryptedFile(doc.encryptedFilePath));
      expect(plain, lastInfo.raw);
    });

    test('the restored vault then unlocks with the same passcode and recovery code', () async {
      final header = await backUpAndSwitchPhones();
      await engineFor(phone).restoreOnNewPhone(header, passcode: goodPass);
      vault.lock();
      expect(await vault.unlockWithPasscode(goodPass), isTrue);
      vault.lock();
      await vault.recoverWithCode(lastInfo.phrase, 'a different passcode');
      expect(vault.isUnlocked, isTrue);
    });

    test('the recovery code works if the passcode is forgotten', () async {
      final header = await backUpAndSwitchPhones();
      await engineFor(phone).restoreOnNewPhone(header, recoveryPhrase: lastInfo.phrase);
      expect((await phone.db.getAllCards()).single.cardLabel, 'Regalia Gold');
    });

    test('a wrong passcode or recovery code restores nothing', () async {
      final header = await backUpAndSwitchPhones();
      await expectLater(
        engineFor(phone).restoreOnNewPhone(header, passcode: 'wrong passcode!!'),
        throwsA(isA<BackupException>().having((e) => e.message, 'message', contains('passcode'))),
      );
      expect(await vault.isVaultInitialized(), isFalse);
      expect(await phone.db.getAllInstitutions(), isEmpty);
    });

    test('a recovery code from another vault is refused', () async {
      final header = await backUpAndSwitchPhones();
      final other = VaultSecurityManager.forTesting(
        storage: const FlutterSecureStorage(),
        biometricStore: FakeBiometricKeyStore(),
        newVaultIterations: 1000,
      );
      final otherPhrase = (await other.setupVault('another good passcode')).phrase;
      await expectLater(
        engineFor(phone).restoreOnNewPhone(header, recoveryPhrase: otherPhrase),
        throwsA(isA<BackupException>()),
      );
    });

    test('an old backup still opens with the passcode it was made with; a new one needs the new passcode', () async {
      await fillPhone(phone);
      await engineFor(phone).backupNow();
      await vault.changePasscode(goodPass, 'my new passcode');
      await engineFor(phone).backupNow();

      final backups = await engineFor(phone).listBackups();
      expect(backups, hasLength(2));
      final newest = backups.first;
      final oldest = backups.last;

      expect(await vault.unwrapBackupKey(newest.slots, passcode: 'my new passcode'), isNotNull);
      expect(await vault.unwrapBackupKey(newest.slots, passcode: goodPass), isNull);
      expect(await vault.unwrapBackupKey(oldest.slots, passcode: goodPass), isNotNull);
    });

    test('a document missing from the backup is skipped, not fatal', () async {
      final header = await backUpAndSwitchPhones();
      cloud.objects.removeWhere((k, _) => k.startsWith('doc-'));
      final summary = await engineFor(phone).restoreOnNewPhone(header, passcode: goodPass);
      expect(summary.missingDocuments, 1);
      expect(summary.cards, 1);
    });

    test('file names from the backup can\'t point outside the document folder', () {
      expect(BackupCodec.isSafeDocumentFile('../../etc/passwd.enc'), isFalse);
      expect(BackupCodec.isSafeDocumentFile('a/b.enc'), isFalse);
      expect(BackupCodec.isSafeDocumentFile('12345678-1234-1234-1234-123456789abc.enc'), isTrue);
    });

    test('files that aren\'t Valey backups, or are from a newer Valey, are refused kindly', () {
      expect(() => BackupCodec.readHeader('x', Uint8List.fromList(utf8.encode('hello'))), throwsA(isA<BackupException>()));
      final newer = utf8.encode(jsonEncode({'format': 'valey-backup', 'version': 99}));
      expect(
        () => BackupCodec.readHeader('x', Uint8List.fromList(newer)),
        throwsA(isA<BackupException>().having((e) => e.message, 'message', contains('newer version'))),
      );
    });
  });

  group('merging into the vault on this phone', () {
    test('local-only changes survive, and backup-only items are added', () async {
      await fillPhone(phone);
      final engine = engineFor(phone);
      await engine.backupNow();
      final header = (await engine.latestBackup())!;

      // After the backup: add a card here.
      await phone.db.upsertCard(card('Added later'));
      final summary = await engine.mergeIntoThisVault(header);

      final labels = (await phone.db.getAllCards()).map((c) => c.cardLabel).toSet();
      expect(labels, {'Regalia Gold', 'Added later'});
      expect(summary.cards, 2);
    });

    test('an item deleted after the backup stays deleted', () async {
      final info = await fillPhone(phone);
      final engine = engineFor(phone);
      await engine.backupNow();
      final header = (await engine.latestBackup())!;

      await Future<void>.delayed(const Duration(milliseconds: 5));
      await phone.db.deleteCard(info.cardId);
      await engine.mergeIntoThisVault(header);
      expect(await phone.db.getAllCards(), isEmpty);
    });

    test('a backup from a different vault is refused', () async {
      await fillPhone(phone);
      await engineFor(phone).backupNow();
      final header = (await engineFor(phone).latestBackup())!;

      final other = await newPhone();
      await vault.setupVault('a totally different one');
      await expectLater(
        engineFor(other).mergeIntoThisVault(header),
        throwsA(isA<BackupException>().having((e) => e.message, 'message', contains('different vault'))),
      );
    });
  });

  group('backup file', () {
    bf.MemoryBackupStorage fromFile(Uint8List bytes) => bf.MemoryBackupStorage(bf.BackupFile.unpack(bytes));

    test('a whole vault survives being saved to one file and restored on a new phone', () async {
      final info = await fillPhone(phone);
      await engineFor(phone).backupNow();
      final file = bf.BackupFile.pack(cloud.objects);

      final other = await newPhone();
      final engine = BackupEngine(storage: fromFile(file), vault: vault, db: other.db, docs: other.docs);
      final header = (await engine.latestBackup())!;
      expect(header.cardCount, 1);
      final summary = await engine.restoreOnNewPhone(header, passcode: goodPass);
      expect(summary.cards, 1);
      expect(summary.documents, 1);
      expect(summary.missingDocuments, 0);
      expect((await other.db.getAllCards()).single.cardLabel, 'Regalia Gold');
      expect(await other.docs.hasEncryptedFile(info.file), isTrue);
    });

    test('importing asks for the right passcode', () async {
      await fillPhone(phone);
      await engineFor(phone).backupNow();
      final engine = BackupEngine(storage: fromFile(bf.BackupFile.pack(cloud.objects)), vault: vault, db: phone.db, docs: phone.docs);
      final header = (await engine.latestBackup())!;
      expect(await engine.canOpen(header, passcode: 'not the passcode'), isFalse);
      expect(await engine.canOpen(header, passcode: goodPass), isTrue);
    });

    test('the file itself reveals nothing readable', () async {
      await fillPhone(phone);
      await engineFor(phone).backupNow();
      final text = latin1.decode(bf.BackupFile.pack(cloud.objects));
      for (final secret in ['Secret Bank', 'Regalia', '4111', 'hunter22', 'Salary']) {
        expect(text, isNot(contains(secret)), reason: secret);
      }
    });

    test('files that are not backups, or are damaged, are refused', () async {
      await fillPhone(phone);
      await engineFor(phone).backupNow();
      final good = bf.BackupFile.pack(cloud.objects);

      expect(() => bf.BackupFile.unpack(Uint8List.fromList(utf8.encode('hello world'))), throwsA(isA<BackupException>()));
      expect(() => bf.BackupFile.unpack(Uint8List(0)), throwsA(isA<BackupException>()));
      expect(() => bf.BackupFile.unpack(good.sublist(0, good.length - 10)), throwsA(isA<BackupException>()), reason: 'cut short');
      expect(() => bf.BackupFile.unpack(Uint8List.fromList(utf8.encode('VALEYBK1'))), throwsA(isA<BackupException>()), reason: 'no manifest');

      final evil = bf.BackupFile.pack({
        ...cloud.objects,
        '../../evil.enc': Uint8List.fromList([1, 2, 3]),
      });
      expect(() => bf.BackupFile.unpack(evil), throwsA(isA<BackupException>()), reason: 'unexpected names are refused');
    });
  });
}

/// Details of the vault filled by the most recent [fillPhone], for assertions.
late ({String cardId, String file, Uint8List raw, String phrase}) lastInfo;
