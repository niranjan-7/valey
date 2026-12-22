import 'package:flutter/foundation.dart';
import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart' as p;
import '../models/institution.dart';
import '../models/bank_account.dart';
import '../models/netbanking_credential.dart';
import '../models/card_item.dart';
import '../models/vault_document.dart';
import '../../core/backup/backup_snapshot.dart';
import '../../core/security/vault_security_manager.dart';

/// One schema step: upgrades the database from `version - 1` to `version`.
typedef Migration = Future<void> Function(DatabaseExecutor db);

class DatabaseHelper {
  DatabaseHelper._({
    String? path,
    int? version,
    Map<int, Migration>? migrations,
  })  : _pathOverride = path,
        _version = version ?? schemaVersion,
        _migrationSteps = migrations ?? schemaMigrations;

  static final DatabaseHelper instance = DatabaseHelper._();

  /// A separate helper for tests, e.g. backed by `inMemoryDatabasePath`
  /// through `sqflite_common_ffi`.
  @visibleForTesting
  factory DatabaseHelper.forTesting({
    required String path,
    int? version,
    Map<int, Migration>? migrations,
  }) =>
      DatabaseHelper._(path: path, version: version, migrations: migrations);

  static const String _dbName = 'valey.db';

  /// Current schema version. Bump it and add an entry to [schemaMigrations]
  /// for every schema change after the first release.
  static const int schemaVersion = 3;

  /// Schema steps keyed by the version they upgrade *to* (2, 3, ...).
  /// Version 1 is created by [_createV1]. Every entry needs a test.
  static final Map<int, Migration> schemaMigrations = {
    // v2: pinned cards.
    2: (db) => db.execute('ALTER TABLE cards ADD COLUMN is_pinned INTEGER NOT NULL DEFAULT 0'),
    // v3: tags (comma separated) and an optional per-card helpline.
    3: (db) async {
      await db.execute("ALTER TABLE cards ADD COLUMN tags TEXT NOT NULL DEFAULT ''");
      await db.execute('ALTER TABLE cards ADD COLUMN helpline TEXT');
    },
  };

  final String? _pathOverride;
  final int _version;
  final Map<int, Migration> _migrationSteps;

  Database? _database;

  Future<Database> get database async {
    return _database ??= await _initDatabase();
  }

  @visibleForTesting
  Future<void> close() async {
    await _database?.close();
    _database = null;
  }

  /// Called after any change to vault data, so a backup can follow.
  VoidCallback? onDataChanged;

  /// Ticks after every change to vault data, so every screen that shows it
  /// (the cards, the banks, the proofs, the radar) can refresh itself, not just
  /// the screen that made the change.
  static final ValueNotifier<int> changes = ValueNotifier<int>(0);

  void _notifyChanged() {
    changes.value++;
    onDataChanged?.call();
  }

  /// Settings that travel to a new phone with a backup.
  static const List<String> backedUpSettings = ['primary_region', 'is_onboarded', 'card_layout_mode'];

  /// Every row exactly as stored (sensitive columns still encrypted), the
  /// deletion records and a few settings, for a backup.
  Future<BackupSnapshot> snapshotForBackup() async {
    final db = await database;
    final tables = <String, List<Map<String, Object?>>>{};
    for (final t in BackupSnapshot.tableOrder) {
      tables[t] = [for (final r in await db.query(t)) Map<String, Object?>.of(r)];
    }
    final stones = [for (final r in await db.query('tombstones')) Map<String, Object?>.of(r)];
    final settings = <String, String>{};
    for (final key in backedUpSettings) {
      final v = await getSetting(key);
      if (v != null) settings[key] = v;
    }
    return BackupSnapshot(tables: tables, tombstones: stones, settings: settings);
  }

  /// Replaces everything in the vault with [snapshot], in one transaction.
  /// Columns this version doesn't know about are ignored.
  Future<void> replaceAllWith(BackupSnapshot snapshot) async {
    final db = await database;
    await db.transaction((txn) async {
      for (final t in BackupSnapshot.tableOrder.reversed) {
        await txn.delete(t);
      }
      await txn.delete('tombstones');

      for (final t in BackupSnapshot.tableOrder) {
        final known = {
          for (final c in await txn.rawQuery('PRAGMA table_info($t)')) c['name'] as String,
        };
        for (final row in snapshot.rows(t)) {
          await txn.insert(t, {for (final e in row.entries) if (known.contains(e.key)) e.key: e.value});
        }
      }
      for (final s in snapshot.tombstones) {
        await txn.insert(
          'tombstones',
          {'table_name': s['table_name'], 'row_id': s['row_id'], 'deleted_at': s['deleted_at']},
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
      for (final e in snapshot.settings.entries) {
        if (!backedUpSettings.contains(e.key)) continue;
        await txn.insert(
          'app_settings',
          {'key': e.key, 'value': e.value},
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
    });
  }

  /// Deletes the whole database file. Used when the vault is erased.
  Future<void> wipeAll() async {
    final path = _pathOverride ?? p.join(await getDatabasesPath(), _dbName);
    await _database?.close();
    _database = null;
    if (path != inMemoryDatabasePath) await deleteDatabase(path);
  }

  Future<Database> _initDatabase() async {
    final path = _pathOverride ?? p.join(await getDatabasesPath(), _dbName);
    return openDatabase(
      path,
      version: _version,
      onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
      onCreate: (db, version) async {
        await _createV1(db);
        await _runMigrations(db, 1, version);
      },
      onUpgrade: _runMigrations,
    );
  }

  Future<void> _runMigrations(Database db, int from, int to) async {
    for (var v = from + 1; v <= to; v++) {
      final step = _migrationSteps[v];
      if (step == null) {
        throw StateError('Missing database migration to version $v');
      }
      await step(db);
    }
  }

  static Future<void> _createV1(DatabaseExecutor db) async {
    // 1. Institutions (Banking Houses)
    await db.execute('''
      CREATE TABLE institutions (
        id TEXT PRIMARY KEY,
        catalog_id TEXT,
        name TEXT NOT NULL,
        country_code TEXT NOT NULL,
        primary_color INTEGER NOT NULL,
        accent_color INTEGER NOT NULL,
        customer_id TEXT,
        phone_banking_pin TEXT,
        support_phone TEXT,
        portal_url TEXT,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL
      )
    ''');

    // 2. Bank Accounts
    await db.execute('''
      CREATE TABLE bank_accounts (
        id TEXT PRIMARY KEY,
        institution_id TEXT NOT NULL,
        account_label TEXT NOT NULL,
        account_type TEXT NOT NULL,
        account_number TEXT NOT NULL,
        routing_code TEXT,
        secondary_identifier TEXT,
        branch_name TEXT,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL,
        FOREIGN KEY (institution_id) REFERENCES institutions(id) ON DELETE CASCADE
      )
    ''');

    // 3. Netbanking Credentials
    await db.execute('''
      CREATE TABLE netbanking_credentials (
        id TEXT PRIMARY KEY,
        institution_id TEXT NOT NULL,
        portal_name TEXT NOT NULL,
        username TEXT NOT NULL,
        password TEXT NOT NULL,
        transaction_pin TEXT,
        security_notes TEXT,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL,
        FOREIGN KEY (institution_id) REFERENCES institutions(id) ON DELETE CASCADE
      )
    ''');

    // 4. Cards (Credit, Debit, Gift)
    await db.execute('''
      CREATE TABLE cards (
        id TEXT PRIMARY KEY,
        institution_id TEXT,
        card_label TEXT NOT NULL,
        card_type TEXT NOT NULL,
        network TEXT NOT NULL,
        card_number TEXT NOT NULL,
        cardholder_name TEXT NOT NULL,
        expiry_month INTEGER NOT NULL,
        expiry_year INTEGER NOT NULL,
        cvv TEXT NOT NULL,
        atm_pin TEXT,
        is_lifetime_free INTEGER NOT NULL DEFAULT 0,
        primary_color INTEGER NOT NULL,
        accent_color INTEGER NOT NULL,
        glow_color INTEGER NOT NULL,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL,
        FOREIGN KEY (institution_id) REFERENCES institutions(id) ON DELETE SET NULL
      )
    ''');

    // 5. Vault Documents (Application PDFs, LTF Proofs, Agreements)
    await db.execute('''
      CREATE TABLE vault_documents (
        id TEXT PRIMARY KEY,
        parent_type TEXT NOT NULL,
        parent_id TEXT NOT NULL,
        title TEXT NOT NULL,
        category TEXT NOT NULL,
        mime_type TEXT NOT NULL,
        file_size_bytes INTEGER NOT NULL,
        encrypted_file_path TEXT NOT NULL,
        notes TEXT,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL
      )
    ''');
    await db.execute(
      'CREATE INDEX idx_documents_parent ON vault_documents(parent_id)',
    );

    // 6. Tombstones: ids of deleted rows, so a backup merge can tell
    //    "deleted here" apart from "never existed here". Rows themselves are
    //    hard-deleted so no secrets linger.
    await db.execute('''
      CREATE TABLE tombstones (
        table_name TEXT NOT NULL,
        row_id TEXT NOT NULL,
        deleted_at TEXT NOT NULL,
        PRIMARY KEY (table_name, row_id)
      )
    ''');

    // 7. Settings
    await db.execute('''
      CREATE TABLE app_settings (
        key TEXT PRIMARY KEY,
        value TEXT NOT NULL
      )
    ''');
  }

  // --- Field-level encryption -------------------------------------------
  //
  // Sensitive columns are sealed with the vault key (AES-256-GCM) and stored
  // as `enc1:<envelope>`. A non-empty sensitive value without the prefix
  // means the database was tampered with or corrupted, and reading it fails.
  static const String _encPrefix = 'enc1:';
  static const Map<String, List<String>> _sensitiveColumns = {
    'institutions': ['customer_id', 'phone_banking_pin'],
    'bank_accounts': ['account_number', 'routing_code', 'secondary_identifier'],
    'netbanking_credentials': ['username', 'password', 'transaction_pin', 'security_notes'],
    'cards': ['card_number', 'cardholder_name', 'cvv', 'atm_pin'],
    'vault_documents': ['notes'],
  };

  @visibleForTesting
  static List<String> sensitiveColumnsOf(String table) => _sensitiveColumns[table]!;

  VaultSecurityManager get _vault => VaultSecurityManager.instance;

  Future<Map<String, dynamic>> _seal(String table, Map<String, dynamic> row) async {
    final out = Map<String, dynamic>.of(row);
    for (final col in _sensitiveColumns[table]!) {
      final v = out[col];
      if (v is String && v.isNotEmpty) {
        out[col] = _encPrefix + await _vault.encryptString(v);
      }
    }
    return out;
  }

  Future<Map<String, dynamic>> _open(String table, Map<String, dynamic> row) async {
    final out = Map<String, dynamic>.of(row);
    for (final col in _sensitiveColumns[table]!) {
      final v = out[col];
      if (v is! String || v.isEmpty) continue;
      if (!v.startsWith(_encPrefix)) {
        throw StateError('Unencrypted value found in $table.$col');
      }
      out[col] = await _vault.decryptString(v.substring(_encPrefix.length));
    }
    return out;
  }

  Future<List<Map<String, dynamic>>> _openAll(
    String table,
    List<Map<String, dynamic>> rows,
  ) async {
    final result = <Map<String, dynamic>>[];
    for (final r in rows) {
      result.add(await _open(table, r));
    }
    return result;
  }

  // --- Writes -----------------------------------------------------------

  static String _now() => DateTime.now().toUtc().toIso8601String();

  /// Insert, or update in place if the id exists. Never uses
  /// `ConflictAlgorithm.replace`, which deletes the old row first and would
  /// fire `ON DELETE CASCADE` on its children.
  Future<void> _upsert(String table, Map<String, dynamic> model) async {
    final row = await _seal(table, model)..['updated_at'] = _now();
    final db = await database;
    await db.transaction((txn) async {
      final updated = await txn.update(
        table,
        row,
        where: 'id = ?',
        whereArgs: [row['id']],
      );
      if (updated == 0) {
        await txn.insert(table, row);
      }
      // Re-creating a row with a previously deleted id un-deletes it.
      await txn.delete(
        'tombstones',
        where: 'table_name = ? AND row_id = ?',
        whereArgs: [table, row['id']],
      );
    });
    _notifyChanged();
  }

  Future<void> _tombstone(DatabaseExecutor txn, String table, Iterable<Object?> ids, String at) async {
    for (final id in ids) {
      await txn.insert(
        'tombstones',
        {'table_name': table, 'row_id': id, 'deleted_at': at},
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
  }

  Future<List<Object?>> _idsWhere(DatabaseExecutor txn, String table, String where, List<Object?> args) async {
    final rows = await txn.query(table, columns: ['id'], where: where, whereArgs: args);
    return rows.map((r) => r['id']).toList();
  }

  /// Deletes a row and records a tombstone, in one transaction.
  Future<int> _deleteById(String table, String id) async {
    final db = await database;
    final n = await db.transaction((txn) async {
      final n = await txn.delete(table, where: 'id = ?', whereArgs: [id]);
      if (n > 0) await _tombstone(txn, table, [id], _now());
      return n;
    });
    if (n > 0) _notifyChanged();
    return n;
  }

  /// Ids of deleted rows, for backup merging.
  Future<List<Map<String, dynamic>>> getTombstones() async {
    final db = await database;
    return db.query('tombstones');
  }

  // --- Institutions ---
  Future<void> upsertInstitution(Institution inst) => _upsert('institutions', inst.toMap());

  Future<List<Institution>> getAllInstitutions() async {
    final db = await database;
    final maps = await db.query('institutions', orderBy: 'name ASC');
    return (await _openAll('institutions', maps)).map((m) => Institution.fromMap(m)).toList();
  }

  Future<Institution?> getInstitutionById(String id) async {
    final db = await database;
    final maps = await db.query('institutions', where: 'id = ?', whereArgs: [id]);
    if (maps.isEmpty) return null;
    return Institution.fromMap(await _open('institutions', maps.first));
  }

  /// Deletes a bank house with its accounts and logins (via cascade) and
  /// unlinks its cards. Every affected row is tombstoned or re-stamped so a
  /// backup merge sees the change. Attached document files are removed by
  /// `DocumentStore`, not here.
  Future<int> deleteInstitution(String id) async {
    final db = await database;
    final deleted = await db.transaction((txn) async {
      final at = _now();
      final where = 'institution_id = ?';
      await _tombstone(txn, 'bank_accounts', await _idsWhere(txn, 'bank_accounts', where, [id]), at);
      await _tombstone(
        txn,
        'netbanking_credentials',
        await _idsWhere(txn, 'netbanking_credentials', where, [id]),
        at,
      );
      await txn.update('cards', {'institution_id': null, 'updated_at': at}, where: where, whereArgs: [id]);
      final n = await txn.delete('institutions', where: 'id = ?', whereArgs: [id]);
      if (n > 0) await _tombstone(txn, 'institutions', [id], at);
      return n;
    });
    if (deleted > 0) _notifyChanged();
    return deleted;
  }

  // --- Bank Accounts ---
  Future<void> upsertBankAccount(BankAccount acc) => _upsert('bank_accounts', acc.toMap());

  Future<List<BankAccount>> getAccountsForInstitution(String institutionId) async {
    final db = await database;
    final maps = await db.query('bank_accounts', where: 'institution_id = ?', whereArgs: [institutionId]);
    return (await _openAll('bank_accounts', maps)).map((m) => BankAccount.fromMap(m)).toList();
  }

  Future<List<BankAccount>> getAllAccounts() async {
    final db = await database;
    final maps = await db.query('bank_accounts');
    return (await _openAll('bank_accounts', maps)).map((m) => BankAccount.fromMap(m)).toList();
  }

  Future<int> deleteBankAccount(String id) => _deleteById('bank_accounts', id);

  // --- Netbanking Credentials ---
  Future<void> upsertNetbankingCredential(NetbankingCredential cred) =>
      _upsert('netbanking_credentials', cred.toMap());

  Future<List<NetbankingCredential>> getCredentialsForInstitution(String institutionId) async {
    final db = await database;
    final maps = await db.query('netbanking_credentials', where: 'institution_id = ?', whereArgs: [institutionId]);
    return (await _openAll('netbanking_credentials', maps)).map((m) => NetbankingCredential.fromMap(m)).toList();
  }

  Future<List<NetbankingCredential>> getAllCredentials() async {
    final db = await database;
    final maps = await db.query('netbanking_credentials');
    return (await _openAll('netbanking_credentials', maps)).map((m) => NetbankingCredential.fromMap(m)).toList();
  }

  Future<int> deleteNetbankingCredential(String id) => _deleteById('netbanking_credentials', id);

  // --- Cards ---
  Future<void> upsertCard(CardItem card) => _upsert('cards', card.toMap());

  Future<List<CardItem>> getAllCards() async {
    final db = await database;
    final maps = await db.query('cards', orderBy: 'created_at DESC');
    return (await _openAll('cards', maps)).map((m) => CardItem.fromMap(m)).toList();
  }

  Future<List<CardItem>> getCardsForInstitution(String institutionId) async {
    final db = await database;
    final maps = await db.query('cards', where: 'institution_id = ?', whereArgs: [institutionId]);
    return (await _openAll('cards', maps)).map((m) => CardItem.fromMap(m)).toList();
  }

  Future<CardItem?> getCardById(String id) async {
    final db = await database;
    final maps = await db.query('cards', where: 'id = ?', whereArgs: [id]);
    if (maps.isEmpty) return null;
    return CardItem.fromMap(await _open('cards', maps.first));
  }

  /// Deletes the card row only. Use `DocumentStore.deleteCardWithDocuments`
  /// from the UI so attached document files are removed too.
  Future<int> deleteCard(String id) => _deleteById('cards', id);

  // --- Vault Documents ---
  Future<void> upsertDocument(VaultDocument doc) => _upsert('vault_documents', doc.toMap());

  Future<List<VaultDocument>> getDocumentsForParent(String parentId) async {
    final db = await database;
    final maps = await db.query('vault_documents', where: 'parent_id = ?', whereArgs: [parentId], orderBy: 'created_at DESC');
    return (await _openAll('vault_documents', maps)).map((m) => VaultDocument.fromMap(m)).toList();
  }

  Future<List<VaultDocument>> getAllDocuments() async {
    final db = await database;
    final maps = await db.query('vault_documents', orderBy: 'created_at DESC');
    return (await _openAll('vault_documents', maps)).map((m) => VaultDocument.fromMap(m)).toList();
  }

  Future<int> deleteDocument(String id) => _deleteById('vault_documents', id);

  // --- Settings ---
  Future<void> setSetting(String key, String value) async {
    final db = await database;
    await db.insert('app_settings', {'key': key, 'value': value}, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<String?> getSetting(String key) async {
    final db = await database;
    final maps = await db.query('app_settings', where: 'key = ?', whereArgs: [key]);
    if (maps.isEmpty) return null;
    return maps.first['value'] as String?;
  }
}
