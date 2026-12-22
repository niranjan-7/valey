/// A copy of everything in the vault, as plain rows. Sensitive columns are
/// still encrypted with the data key, exactly as they sit in the database.
class BackupSnapshot {
  const BackupSnapshot({
    required this.tables,
    required this.tombstones,
    required this.settings,
  });

  /// Tables in the order they must be inserted (parents before children).
  static const List<String> tableOrder = [
    'institutions',
    'bank_accounts',
    'netbanking_credentials',
    'cards',
    'vault_documents',
  ];

  /// table name -> rows
  final Map<String, List<Map<String, Object?>>> tables;

  /// Ids of rows that were deleted: `{table_name, row_id, deleted_at}`.
  final List<Map<String, Object?>> tombstones;

  /// A few app settings worth carrying to a new phone.
  final Map<String, String> settings;

  List<Map<String, Object?>> rows(String table) => tables[table] ?? const [];

  /// Encrypted document files the vault refers to.
  Set<String> get documentFiles => {
        for (final r in rows('vault_documents'))
          if (r['encrypted_file_path'] is String) r['encrypted_file_path'] as String,
      };

  /// How many of each kind, for showing before anything is decrypted.
  Map<String, int> get counts => {for (final t in tableOrder) t: rows(t).length};

  Map<String, dynamic> toJson() => {'tables': tables, 'tombstones': tombstones, 'settings': settings};

  factory BackupSnapshot.fromJson(Map<String, dynamic> json) {
    final rawTables = json['tables'] as Map<String, dynamic>;
    return BackupSnapshot(
      tables: {
        for (final t in tableOrder)
          t: [for (final r in (rawTables[t] as List? ?? const [])) Map<String, Object?>.from(r as Map)],
      },
      tombstones: [for (final r in (json['tombstones'] as List? ?? const [])) Map<String, Object?>.from(r as Map)],
      settings: Map<String, String>.from(json['settings'] as Map? ?? const {}),
    );
  }

  static const BackupSnapshot empty = BackupSnapshot(tables: {}, tombstones: [], settings: {});
}

/// Combines this phone's data with a backup's.
///
/// * A row on both sides: the one with the newer `updated_at` wins.
/// * A row on one side only: kept, unless the other side deleted it *after*
///   it was last changed.
/// * Deleting and re-creating the same row: the newer of the two wins.
/// * Children of a deleted bank house go with it.
/// * Settings already on this phone win.
class BackupMerge {
  const BackupMerge._();

  static DateTime _time(Object? v) =>
      DateTime.tryParse('$v')?.toUtc() ?? DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);

  static BackupSnapshot merge(BackupSnapshot local, BackupSnapshot remote) {
    // 1. Newest version of every row.
    final merged = <String, Map<String, Map<String, Object?>>>{};
    for (final table in BackupSnapshot.tableOrder) {
      final byId = <String, Map<String, Object?>>{};
      for (final row in [...local.rows(table), ...remote.rows(table)]) {
        final id = row['id'] as String?;
        if (id == null) continue;
        final existing = byId[id];
        if (existing == null || _time(row['updated_at']).isAfter(_time(existing['updated_at']))) {
          byId[id] = row;
        }
      }
      merged[table] = byId;
    }

    // 2. Latest deletion time for every deleted row, from both sides.
    final deletions = <String, Map<String, Object?>>{};
    for (final t in [...local.tombstones, ...remote.tombstones]) {
      final key = '${t['table_name']}|${t['row_id']}';
      final existing = deletions[key];
      if (existing == null || _time(t['deleted_at']).isAfter(_time(existing['deleted_at']))) {
        deletions[key] = t;
      }
    }

    // 3. Apply deletions; a row changed after its deletion survives.
    final keptTombstones = <Map<String, Object?>>[];
    for (final t in deletions.values) {
      final row = merged[t['table_name']]?[t['row_id']];
      if (row == null) {
        keptTombstones.add(t);
      } else if (!_time(row['updated_at']).isAfter(_time(t['deleted_at']))) {
        merged[t['table_name']]!.remove(t['row_id']);
        keptTombstones.add(t);
      }
    }

    // 4. Nothing may point at a bank house that no longer exists.
    final institutionIds = merged['institutions']!.keys.toSet();
    final now = DateTime.now().toUtc().toIso8601String();
    for (final child in ['bank_accounts', 'netbanking_credentials']) {
      final orphans = [
        for (final e in merged[child]!.entries)
          if (!institutionIds.contains(e.value['institution_id'])) e.key,
      ];
      for (final id in orphans) {
        merged[child]!.remove(id);
        keptTombstones.add({'table_name': child, 'row_id': id, 'deleted_at': now});
      }
    }
    for (final card in merged['cards']!.values) {
      final inst = card['institution_id'];
      if (inst != null && !institutionIds.contains(inst)) {
        card['institution_id'] = null;
        card['updated_at'] = now;
      }
    }

    return BackupSnapshot(
      tables: {
        for (final t in BackupSnapshot.tableOrder)
          t: (merged[t]!.values.toList()..sort((a, b) => '${a['id']}'.compareTo('${b['id']}'))),
      },
      tombstones: keptTombstones,
      settings: {...remote.settings, ...local.settings},
    );
  }
}
