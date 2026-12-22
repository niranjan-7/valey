import 'dart:convert';
import 'dart:typed_data';
import 'backup_snapshot.dart';
import 'backup_storage.dart';

/// What can be read from a backup *without* the passcode: when it was made,
/// roughly how big it is, and the wrapped key slots needed to open it.
class BackupHeader {
  const BackupHeader({
    required this.name,
    required this.createdAt,
    required this.counts,
    required this.documentFiles,
    required this.slots,
    required this.body,
  });

  /// Object name in the backup location.
  final String name;
  final DateTime createdAt;
  final Map<String, int> counts;
  final List<String> documentFiles;

  /// `{passcode: {...}, recovery: {...}}`: the data key, wrapped.
  final Map<String, dynamic> slots;

  /// The encrypted snapshot.
  final String body;

  int get cardCount => counts['cards'] ?? 0;
}

/// The backup file format.
///
/// A backup is a manifest (this class) plus one object per document. The
/// manifest is JSON. The only things in the clear are the format version, the
/// time, a few counts and the wrapped key slots. Everything else, bank names
/// and labels included, is inside [BackupHeader.body], encrypted with the
/// vault's data key. Documents are stored exactly as on the phone, already
/// encrypted with the same key.
class BackupCodec {
  const BackupCodec._();

  static const String format = 'valey-backup';
  static const int version = 1;
  static const int keepVersions = 7;

  static final RegExp _manifestName = RegExp(r'^valey-manifest-(\d+)\.json$');

  /// Only file names we create ourselves are ever read or written locally.
  static final RegExp _documentFile = RegExp(r'^[0-9a-fA-F-]{36}\.enc$');

  static String manifestName(DateTime at) => 'valey-manifest-${at.toUtc().millisecondsSinceEpoch}.json';
  static bool isManifest(String name) => _manifestName.hasMatch(name);
  static bool isDocumentObject(String name) => name.startsWith('doc-');
  static String documentObject(String file) => 'doc-$file';
  static bool isSafeDocumentFile(String file) => _documentFile.hasMatch(file);

  /// Builds a manifest. [encrypt] seals text with the vault's data key.
  static Future<Uint8List> encode({
    required BackupSnapshot snapshot,
    required Map<String, dynamic> slots,
    required DateTime createdAt,
    required Future<String> Function(String plaintext) encrypt,
  }) async {
    final body = await encrypt(jsonEncode(snapshot.toJson()));
    final manifest = {
      'format': format,
      'version': version,
      'created': createdAt.toUtc().toIso8601String(),
      'counts': snapshot.counts,
      'docs': snapshot.documentFiles.toList()..sort(),
      'slots': slots,
      'body': body,
    };
    return Uint8List.fromList(utf8.encode(jsonEncode(manifest)));
  }

  /// Reads the clear part of a manifest. Throws [BackupException] if the
  /// bytes aren't a Valey backup this version understands.
  static BackupHeader readHeader(String name, Uint8List bytes) {
    try {
      final m = jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
      if (m['format'] != format) throw const FormatException('wrong format');
      final v = m['version'] as int;
      if (v > version) {
        throw const BackupException('This backup was made by a newer version of Valey. Update the app and try again.');
      }
      final files = [for (final f in (m['docs'] as List)) f as String];
      return BackupHeader(
        name: name,
        createdAt: DateTime.parse(m['created'] as String).toUtc(),
        counts: Map<String, int>.from(m['counts'] as Map),
        documentFiles: files.where(isSafeDocumentFile).toList(),
        slots: Map<String, dynamic>.from(m['slots'] as Map),
        body: m['body'] as String,
      );
    } on BackupException {
      rethrow;
    } catch (_) {
      throw const BackupException('That file isn\'t a readable Valey backup.');
    }
  }

  /// Opens the encrypted part. [decrypt] must use the right data key.
  static Future<BackupSnapshot> decodeBody(
    BackupHeader header,
    Future<String> Function(String envelope) decrypt,
  ) async {
    final json = jsonDecode(await decrypt(header.body)) as Map<String, dynamic>;
    return BackupSnapshot.fromJson(json);
  }

  /// Manifests from [objects], newest first.
  static List<BackupObject> manifestsNewestFirst(Iterable<BackupObject> objects) {
    int stamp(BackupObject o) => int.parse(_manifestName.firstMatch(o.name)!.group(1)!);
    return objects.where((o) => isManifest(o.name)).toList()..sort((a, b) => stamp(b).compareTo(stamp(a)));
  }
}
