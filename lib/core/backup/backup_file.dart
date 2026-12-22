import 'dart:convert';
import 'dart:typed_data';
import 'backup_codec.dart';
import 'backup_storage.dart';

/// A backup held in memory. The normal backup engine writes to and reads from
/// this, and [BackupFile] turns it into a single file, so a file backup is
/// exactly the same encrypted data as a Drive backup.
class MemoryBackupStorage implements BackupStorage {
  MemoryBackupStorage([Map<String, Uint8List>? initial]) : _objects = {...?initial};

  final Map<String, Uint8List> _objects;
  final Map<String, DateTime> _modified = {};

  Map<String, Uint8List> get objects => Map.unmodifiable(_objects);

  @override
  Future<List<BackupObject>> list() async => [
        for (final e in _objects.entries)
          BackupObject(name: e.key, size: e.value.length, modified: _modified[e.key] ?? DateTime.fromMillisecondsSinceEpoch(0)),
      ];

  @override
  Future<void> put(String name, Uint8List bytes) async {
    _objects[name] = bytes;
    _modified[name] = DateTime.now();
  }

  @override
  Future<Uint8List> get(String name) async {
    final bytes = _objects[name];
    if (bytes == null) throw BackupException('"$name" isn\'t in this backup file.');
    return bytes;
  }

  @override
  Future<void> delete(String name) async {
    _objects.remove(name);
    _modified.remove(name);
  }
}

/// One-file container for a backup: `.valeybackup`.
///
/// Layout: the 8 bytes `VALEYBK1`, then for every object a 2-byte name
/// length, the name, a 4-byte data length and the data. Everything inside is
/// already encrypted (see [BackupCodec]); the container adds no secrets and no
/// extra protection of its own.
class BackupFile {
  const BackupFile._();

  static const extension = 'valeybackup';
  static final List<int> _magic = utf8.encode('VALEYBK1');

  /// Biggest file Valey will read into memory.
  static const int maxBytes = 512 * 1024 * 1024;
  static const int _maxEntries = 5000;

  static String fileName(DateTime at) {
    final d = at.toLocal();
    String two(int n) => n.toString().padLeft(2, '0');
    return 'valey-backup-${d.year}-${two(d.month)}-${two(d.day)}.$extension';
  }

  static Uint8List pack(Map<String, Uint8List> objects) {
    final out = BytesBuilder(copy: false)..add(_magic);
    for (final e in objects.entries) {
      final name = utf8.encode(e.key);
      final header = ByteData(2)..setUint16(0, name.length);
      final size = ByteData(4)..setUint32(0, e.value.length);
      out
        ..add(header.buffer.asUint8List())
        ..add(name)
        ..add(size.buffer.asUint8List())
        ..add(e.value);
    }
    return out.toBytes();
  }

  /// Reads a container. Anything that isn't a well-formed Valey backup is
  /// refused with a plain message, and only names Valey itself creates are
  /// accepted, so a hostile file can't smuggle in odd file names.
  static Map<String, Uint8List> unpack(Uint8List bytes) {
    const notBackup = BackupException('That file isn\'t a Valey backup.');
    if (bytes.length < _magic.length) throw notBackup;
    for (var i = 0; i < _magic.length; i++) {
      if (bytes[i] != _magic[i]) throw notBackup;
    }
    final view = ByteData.sublistView(bytes);
    final objects = <String, Uint8List>{};
    var pos = _magic.length;
    const damaged = BackupException('This backup file is damaged or cut short.');
    while (pos < bytes.length) {
      if (objects.length >= _maxEntries) throw damaged;
      if (pos + 2 > bytes.length) throw damaged;
      final nameLen = view.getUint16(pos);
      pos += 2;
      if (nameLen == 0 || nameLen > 128 || pos + nameLen + 4 > bytes.length) throw damaged;
      final String name;
      try {
        name = utf8.decode(bytes.sublist(pos, pos + nameLen));
      } on FormatException {
        throw damaged;
      }
      pos += nameLen;
      final size = view.getUint32(pos);
      pos += 4;
      if (size > bytes.length - pos) throw damaged;
      final valid = BackupCodec.isManifest(name) ||
          (BackupCodec.isDocumentObject(name) && BackupCodec.isSafeDocumentFile(name.substring(4)));
      if (!valid || objects.containsKey(name)) throw notBackup;
      objects[name] = Uint8List.sublistView(bytes, pos, pos + size);
      pos += size;
    }
    if (!objects.keys.any(BackupCodec.isManifest)) throw notBackup;
    return objects;
  }
}
