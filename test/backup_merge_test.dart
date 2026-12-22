import 'package:flutter_test/flutter_test.dart';
import 'package:valey/core/backup/backup_snapshot.dart';

Map<String, Object?> row(String id, String updated, {Map<String, Object?> extra = const {}}) =>
    {'id': id, 'updated_at': updated, ...extra};

Map<String, Object?> stone(String table, String id, String at) =>
    {'table_name': table, 'row_id': id, 'deleted_at': at};

BackupSnapshot snap({
  List<Map<String, Object?>> institutions = const [],
  List<Map<String, Object?>> accounts = const [],
  List<Map<String, Object?>> logins = const [],
  List<Map<String, Object?>> cards = const [],
  List<Map<String, Object?>> docs = const [],
  List<Map<String, Object?>> tombstones = const [],
  Map<String, String> settings = const {},
}) =>
    BackupSnapshot(
      tables: {
        'institutions': institutions,
        'bank_accounts': accounts,
        'netbanking_credentials': logins,
        'cards': cards,
        'vault_documents': docs,
      },
      tombstones: tombstones,
      settings: settings,
    );

const t1 = '2026-11-01T10:00:00.000Z';
const t2 = '2026-11-02T10:00:00.000Z';
const t3 = '2026-11-03T10:00:00.000Z';

Map<String, Object?>? find(BackupSnapshot s, String table, String id) {
  for (final r in s.rows(table)) {
    if (r['id'] == id) return r;
  }
  return null;
}

void main() {
  group('rows on both sides', () {
    test('the newer version wins, whichever side it is on', () {
      final local = snap(cards: [row('a', t2, extra: {'card_label': 'local newer'}), row('b', t1, extra: {'card_label': 'local older'})]);
      final remote = snap(cards: [row('a', t1, extra: {'card_label': 'remote older'}), row('b', t3, extra: {'card_label': 'remote newer'})]);
      final m = BackupMerge.merge(local, remote);
      expect(find(m, 'cards', 'a')!['card_label'], 'local newer');
      expect(find(m, 'cards', 'b')!['card_label'], 'remote newer');
    });

    test('rows on one side only are kept', () {
      final m = BackupMerge.merge(snap(cards: [row('local-only', t1)]), snap(cards: [row('remote-only', t1)]));
      expect(m.rows('cards').map((r) => r['id']), unorderedEquals(['local-only', 'remote-only']));
    });

    test('merging is repeatable: merging the result with either side changes nothing', () {
      final local = snap(cards: [row('a', t2), row('b', t1)], institutions: [row('i', t1)]);
      final remote = snap(cards: [row('a', t1), row('c', t3)], institutions: [row('i', t2)]);
      final m = BackupMerge.merge(local, remote);
      for (final other in [local, remote]) {
        final again = BackupMerge.merge(m, other);
        expect(again.rows('cards').map((r) => '${r['id']}@${r['updated_at']}').toList(),
            m.rows('cards').map((r) => '${r['id']}@${r['updated_at']}').toList());
      }
    });
  });

  group('deletions', () {
    test('a deletion newer than the row removes it', () {
      final local = snap(cards: [row('a', t1)]);
      final remote = snap(tombstones: [stone('cards', 'a', t2)]);
      final m = BackupMerge.merge(local, remote);
      expect(find(m, 'cards', 'a'), isNull);
      expect(m.tombstones, hasLength(1));
    });

    test('a row changed after its deletion survives, and the deletion record goes', () {
      final local = snap(cards: [row('a', t3)]);
      final remote = snap(tombstones: [stone('cards', 'a', t2)]);
      final m = BackupMerge.merge(local, remote);
      expect(find(m, 'cards', 'a'), isNotNull);
      expect(m.tombstones, isEmpty);
    });

    test('deleting on this phone also removes it from an older backup\'s copy', () {
      final local = snap(tombstones: [stone('cards', 'a', t2)]);
      final remote = snap(cards: [row('a', t1)]);
      expect(find(BackupMerge.merge(local, remote), 'cards', 'a'), isNull);
    });

    test('deletion records from both sides are kept, latest time first', () {
      final local = snap(tombstones: [stone('cards', 'a', t1)]);
      final remote = snap(tombstones: [stone('cards', 'a', t3), stone('cards', 'b', t2)]);
      final m = BackupMerge.merge(local, remote);
      expect(m.tombstones, hasLength(2));
      expect(m.tombstones.firstWhere((t) => t['row_id'] == 'a')['deleted_at'], t3);
    });
  });

  group('links between items', () {
    test('accounts and logins of a deleted bank go with it; cards are kept but unlinked', () {
      final local = snap(
        institutions: [row('bank', t1)],
        accounts: [row('acc', t1, extra: {'institution_id': 'bank'})],
        logins: [row('login', t1, extra: {'institution_id': 'bank'})],
        cards: [row('card', t1, extra: {'institution_id': 'bank'})],
      );
      final remote = snap(tombstones: [stone('institutions', 'bank', t2)]);
      final m = BackupMerge.merge(local, remote);

      expect(find(m, 'institutions', 'bank'), isNull);
      expect(find(m, 'bank_accounts', 'acc'), isNull);
      expect(find(m, 'netbanking_credentials', 'login'), isNull);
      expect(find(m, 'cards', 'card'), isNotNull);
      expect(find(m, 'cards', 'card')!['institution_id'], isNull);
      expect(m.tombstones.map((t) => t['row_id']), containsAll(['bank', 'acc', 'login']));
    });

    test('children whose bank is present are untouched', () {
      final m = BackupMerge.merge(
        snap(institutions: [row('bank', t1)], accounts: [row('acc', t1, extra: {'institution_id': 'bank'})]),
        BackupSnapshot.empty,
      );
      expect(find(m, 'bank_accounts', 'acc'), isNotNull);
    });
  });

  group('settings and shape', () {
    test('settings already on this phone win; missing ones come from the backup', () {
      final m = BackupMerge.merge(
        snap(settings: {'card_layout_mode': 'list'}),
        snap(settings: {'card_layout_mode': 'stack', 'primary_region': 'india'}),
      );
      expect(m.settings, {'card_layout_mode': 'list', 'primary_region': 'india'});
    });

    test('merging with nothing gives the same data back', () {
      final local = snap(cards: [row('a', t1)], institutions: [row('i', t1)]);
      final m = BackupMerge.merge(local, BackupSnapshot.empty);
      expect(m.rows('cards'), hasLength(1));
      expect(m.rows('institutions'), hasLength(1));
    });

    test('a snapshot survives being written and read back', () {
      final s = snap(cards: [row('a', t1, extra: {'card_label': 'x', 'expiry_month': 12})], tombstones: [stone('cards', 'z', t2)], settings: {'k': 'v'});
      final back = BackupSnapshot.fromJson(s.toJson());
      expect(back.rows('cards').single['card_label'], 'x');
      expect(back.rows('cards').single['expiry_month'], 12);
      expect(back.tombstones.single['row_id'], 'z');
      expect(back.settings, {'k': 'v'});
      expect(back.counts['cards'], 1);
    });
  });
}
