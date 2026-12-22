import 'dart:io';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:valey/core/security/vault_security_manager.dart';
import 'package:valey/data/database/database_helper.dart';
import 'package:valey/data/models/bank_account.dart';
import 'package:valey/data/models/card_item.dart';
import 'package:valey/data/models/institution.dart';
import 'package:valey/data/models/netbanking_credential.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  late DatabaseHelper db;

  setUp(() async {
    FlutterSecureStorage.setMockInitialValues({});
    final vault = VaultSecurityManager.instance;
    vault.newVaultIterations = 1000;
    await vault.setupVault('correct horse battery');
    db = DatabaseHelper.forTesting(path: inMemoryDatabasePath);
  });

  tearDown(() async {
    await db.close();
    VaultSecurityManager.instance.lock();
  });

  CardItem sampleCard({String? id, String? institutionId}) => CardItem(
        id: id,
        institutionId: institutionId,
        cardLabel: 'Regalia',
        cardNumber: '4111111111111111',
        cardholderName: 'TEST USER',
        expiryMonth: 11,
        expiryYear: 2030,
        cvv: '123',
        atmPin: '9876',
      );

  Future<List<String>> columns(String table) async {
    final raw = await db.database;
    final info = await raw.rawQuery('PRAGMA table_info($table)');
    return info.map((r) => r['name'] as String).toList();
  }

  group('schema v1', () {
    test('has updated_at everywhere, catalog_id, tombstones, no tracking fields', () async {
      for (final t in ['institutions', 'bank_accounts', 'netbanking_credentials', 'cards', 'vault_documents']) {
        expect(await columns(t), contains('updated_at'), reason: t);
      }
      expect(await columns('institutions'), contains('catalog_id'));
      expect(await columns('cards'), isNot(contains('billing_cycle_day')));
      expect(await columns('cards'), isNot(contains('gift_card_balance')));
      expect(await columns('tombstones'), containsAll(['table_name', 'row_id', 'deleted_at']));
    });

    test('foreign keys are enforced', () async {
      final raw = await db.database;
      final fk = await raw.rawQuery('PRAGMA foreign_keys');
      expect(fk.first.values.first, 1);
      final orphan = BankAccount(institutionId: 'missing', accountLabel: 'x', accountNumber: '1');
      expect(() => db.upsertBankAccount(orphan), throwsA(isA<DatabaseException>()));
    });
  });

  group('field-level encryption', () {
    test('sensitive card fields are sealed on disk and readable via the API', () async {
      final card = sampleCard();
      await db.upsertCard(card);

      final raw = (await (await db.database).query('cards')).single;
      for (final col in DatabaseHelper.sensitiveColumnsOf('cards')) {
        expect(raw[col] as String, startsWith('enc1:'), reason: col);
      }
      expect(raw['card_number'], isNot(contains('4111')));
      expect(raw['card_label'], 'Regalia'); // non-sensitive stays plain

      final back = (await db.getAllCards()).single;
      expect(back.cardNumber, '4111111111111111');
      expect(back.cvv, '123');
      expect(back.atmPin, '9876');
    });

    test('netbanking passwords are sealed', () async {
      final bank = Institution(name: 'Test Bank');
      await db.upsertInstitution(bank);
      await db.upsertNetbankingCredential(
        NetbankingCredential(institutionId: bank.id, username: 'user1', password: 'hunter22'),
      );
      final raw = (await (await db.database).query('netbanking_credentials')).single;
      expect(raw['password'] as String, startsWith('enc1:'));
      expect((await db.getAllCredentials()).single.password, 'hunter22');
    });

    test('a plaintext value written behind the app\'s back is rejected', () async {
      final card = sampleCard();
      await db.upsertCard(card);
      await (await db.database).update('cards', {'cvv': '999'}, where: 'id = ?', whereArgs: [card.id]);
      expect(() => db.getAllCards(), throwsStateError);
    });
  });

  group('upsert and delete', () {
    test('re-saving a bank updates it in place and keeps its children', () async {
      final bank = Institution(name: 'Old Name');
      await db.upsertInstitution(bank);
      await db.upsertBankAccount(BankAccount(institutionId: bank.id, accountLabel: 'Salary', accountNumber: '123456'));
      final firstStamp = (await (await db.database).query('institutions')).single['updated_at'];

      await Future<void>.delayed(const Duration(milliseconds: 5));
      await db.upsertInstitution(Institution(id: bank.id, name: 'New Name', createdAt: bank.createdAt));

      expect((await db.getAllInstitutions()).single.name, 'New Name');
      expect(await db.getAccountsForInstitution(bank.id), hasLength(1));
      final secondStamp = (await (await db.database).query('institutions')).single['updated_at'];
      expect(secondStamp, isNot(firstStamp));
    });

    test('deleting a bank cascades, tombstones children and unlinks cards', () async {
      final bank = Institution(name: 'Bank');
      await db.upsertInstitution(bank);
      final acc = BankAccount(institutionId: bank.id, accountLabel: 'A', accountNumber: '1');
      final cred = NetbankingCredential(institutionId: bank.id, username: 'u', password: 'p');
      final card = sampleCard(institutionId: bank.id);
      await db.upsertBankAccount(acc);
      await db.upsertNetbankingCredential(cred);
      await db.upsertCard(card);

      expect(await db.deleteInstitution(bank.id), 1);

      expect(await db.getAllAccounts(), isEmpty);
      expect(await db.getAllCredentials(), isEmpty);
      final survivingCard = (await db.getAllCards()).single;
      expect(survivingCard.institutionId, isNull);

      final stones = await db.getTombstones();
      final ids = stones.map((s) => '${s['table_name']}:${s['row_id']}').toSet();
      expect(ids, containsAll([
        'institutions:${bank.id}',
        'bank_accounts:${acc.id}',
        'netbanking_credentials:${cred.id}',
      ]));
    });

    test('deleting a card tombstones it; re-creating the id clears the tombstone', () async {
      final card = sampleCard();
      await db.upsertCard(card);
      await db.deleteCard(card.id);
      expect(await db.getAllCards(), isEmpty);
      expect((await db.getTombstones()).single['row_id'], card.id);

      await db.upsertCard(sampleCard(id: card.id));
      expect(await db.getTombstones(), isEmpty);
    });
  });

  group('migrations', () {
    late Directory tmp;
    setUp(() async => tmp = await Directory.systemTemp.createTemp('valey_db_'));
    tearDown(() async => tmp.delete(recursive: true));

    test('upgrading runs each step in order', () async {
      final path = p.join(tmp.path, 'm.db');
      final v1 = DatabaseHelper.forTesting(path: path, version: 1, migrations: {});
      await v1.upsertInstitution(Institution(name: 'Kept'));
      await v1.close();

      final v2 = DatabaseHelper.forTesting(
        path: path,
        version: 2,
        migrations: {
          2: (d) => d.execute('ALTER TABLE institutions ADD COLUMN nickname TEXT'),
        },
      );
      final raw = await v2.database;
      final cols = (await raw.rawQuery('PRAGMA table_info(institutions)')).map((r) => r['name']);
      expect(cols, contains('nickname'));
      expect((await v2.getAllInstitutions()).single.name, 'Kept');
      await v2.close();
    });

    test('the real v1 to v2 upgrade adds pinned cards and keeps data', () async {
      final path = p.join(tmp.path, 'real.db');
      final v1 = DatabaseHelper.forTesting(path: path, version: 1, migrations: {});
      await v1.upsertInstitution(Institution(name: 'Old bank'));
      await v1.close();

      final now = DatabaseHelper.forTesting(path: path);
      final raw = await now.database;
      final cols = (await raw.rawQuery('PRAGMA table_info(cards)')).map((r) => r['name']);
      expect(cols, containsAll(['is_pinned', 'tags', 'helpline']));
      expect((await now.getAllInstitutions()).single.name, 'Old bank');
      await now.close();
    });

    test('a missing migration step fails loudly', () async {
      final path = p.join(tmp.path, 'm2.db');
      final v1 = DatabaseHelper.forTesting(path: path, version: 1, migrations: {});
      await v1.database;
      await v1.close();

      final v3 = DatabaseHelper.forTesting(path: path, version: 3, migrations: {
        2: (d) => d.execute('ALTER TABLE cards ADD COLUMN x TEXT'),
      });
      await expectLater(v3.database, throwsStateError);
    });
  });
}
