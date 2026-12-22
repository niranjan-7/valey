import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:valey/data/database/database_helper.dart';
import 'package:valey/data/models/institution.dart';

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  test('saving or deleting data tells every screen to refresh', () async {
    final db = DatabaseHelper.forTesting(path: inMemoryDatabasePath);
    final start = DatabaseHelper.changes.value;
    final bank = Institution(name: 'Axis Bank');
    await db.upsertInstitution(bank);
    expect(DatabaseHelper.changes.value, greaterThan(start), reason: 'a new bank must show up on the Banks tab');
    final afterSave = DatabaseHelper.changes.value;
    await db.deleteInstitution(bank.id);
    expect(DatabaseHelper.changes.value, greaterThan(afterSave));
    await db.close();
  });
}
