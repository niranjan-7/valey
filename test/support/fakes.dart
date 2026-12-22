import 'dart:typed_data';
import 'package:valey/core/backup/backup_storage.dart';
import 'package:valey/core/security/biometric_key_store.dart';
import 'package:valey/core/security/lockout_policy.dart';

/// Stand-in for the hardware biometric store.
class FakeBiometricKeyStore implements BiometricKeyStore {
  String? secret;
  @override
  Future<BiometricAvailability> availability() async => BiometricAvailability.available;
  @override
  Future<void> write(String s) async => secret = s;
  @override
  Future<String?> read() async => secret;
  @override
  Future<void> delete() async => secret = null;
}

/// A clock the test controls.
class FakeClock implements DeviceClock {
  int wallMs = DateTime(2026, 11, 25, 12).millisecondsSinceEpoch;
  int elapsedMs = 5 * 60 * 1000;
  int boot = 7;

  @override
  Future<ClockSnapshot> now() async => ClockSnapshot(wallMs: wallMs, elapsedMs: elapsedMs, boot: boot);
}

/// A backup location held in memory, with counters and failure switches.
class MemoryBackupStorage implements BackupStorage {
  final Map<String, Uint8List> objects = {};
  final Map<String, DateTime> modified = {};
  int puts = 0;
  int gets = 0;
  Object? failNextWith;

  void _maybeFail() {
    final f = failNextWith;
    if (f != null) {
      failNextWith = null;
      throw f;
    }
  }

  @override
  Future<List<BackupObject>> list() async {
    _maybeFail();
    return [
      for (final e in objects.entries)
        BackupObject(name: e.key, size: e.value.length, modified: modified[e.key] ?? DateTime(2026)),
    ];
  }

  @override
  Future<void> put(String name, Uint8List bytes) async {
    _maybeFail();
    puts++;
    objects[name] = Uint8List.fromList(bytes);
    modified[name] = DateTime.now();
  }

  @override
  Future<Uint8List> get(String name) async {
    _maybeFail();
    gets++;
    final o = objects[name];
    if (o == null) throw const BackupException('Not found in the backup.');
    return o;
  }

  @override
  Future<void> delete(String name) async {
    _maybeFail();
    objects.remove(name);
    modified.remove(name);
  }

  List<String> get manifestNames => objects.keys.where((n) => n.startsWith('valey-manifest-')).toList()..sort();
  List<String> get documentNames => objects.keys.where((n) => n.startsWith('doc-')).toList()..sort();
}
