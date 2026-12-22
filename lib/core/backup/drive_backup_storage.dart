import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:http/http.dart' as http;
import 'backup_storage.dart';

/// Backups in the hidden "app data" folder of the user's Google Drive.
///
/// That folder belongs to Valey alone: it doesn't show up in the user's Drive,
/// other apps can't see it, and the `drive.appdata` permission is the
/// narrowest Drive offers. Everything uploaded is already encrypted, so
/// Google only ever sees opaque files.
///
/// This is the only code that talks to Google's servers. [headers] supplies
/// the `Authorization` header (see `GoogleDriveAuth`).
class DriveBackupStorage implements BackupStorage {
  DriveBackupStorage({required this.headers, http.Client? client}) : _client = client ?? http.Client();

  /// Fresh `Authorization` headers, or throws [BackupException] if the user
  /// has to sign in again.
  final Future<Map<String, String>> Function() headers;
  final http.Client _client;

  static const String _api = 'https://www.googleapis.com/drive/v3';
  static const String _upload = 'https://www.googleapis.com/upload/drive/v3';
  static const String _folder = 'appDataFolder';

  /// Larger uploads use Drive's resumable protocol.
  static const int simpleUploadLimit = 5 * 1024 * 1024;

  static const Duration _timeout = Duration(minutes: 2);

  // --- BackupStorage ----------------------------------------------------------

  @override
  Future<List<BackupObject>> list() async {
    final objects = <BackupObject>[];
    String? pageToken;
    do {
      final uri = Uri.parse('$_api/files').replace(queryParameters: {
        'spaces': _folder,
        'pageSize': '1000',
        'fields': 'nextPageToken,files(id,name,size,modifiedTime)',
        'pageToken': ?pageToken,
      });
      final json = _json(await _send('GET', uri));
      for (final f in (json['files'] as List? ?? const [])) {
        final m = f as Map<String, dynamic>;
        objects.add(BackupObject(
          name: m['name'] as String,
          size: int.tryParse('${m['size']}') ?? 0,
          modified: DateTime.tryParse('${m['modifiedTime']}') ?? DateTime.fromMillisecondsSinceEpoch(0),
        ));
      }
      pageToken = json['nextPageToken'] as String?;
    } while (pageToken != null);
    return objects;
  }

  @override
  Future<void> put(String name, Uint8List bytes) async {
    final existing = await _idsFor(name);
    final id = existing.isEmpty ? null : existing.first;
    if (bytes.length <= simpleUploadLimit) {
      if (id == null) {
        await _createMultipart(name, bytes);
      } else {
        await _send(
          'PATCH',
          Uri.parse('$_upload/files/$id').replace(queryParameters: {'uploadType': 'media'}),
          body: bytes,
          contentType: 'application/octet-stream',
        );
      }
    } else {
      await _uploadResumable(name, bytes, existingId: id);
    }
    // Drive allows two files with one name; keep only one.
    for (final extra in existing.skip(1)) {
      await _send('DELETE', Uri.parse('$_api/files/$extra'));
    }
  }

  @override
  Future<Uint8List> get(String name) async {
    final ids = await _idsFor(name);
    if (ids.isEmpty) throw const BackupException('Not found in the backup.');
    final r = await _send(
      'GET',
      Uri.parse('$_api/files/${ids.first}').replace(queryParameters: {'alt': 'media'}),
    );
    _check(r);
    return r.bodyBytes;
  }

  @override
  Future<void> delete(String name) async {
    for (final id in await _idsFor(name)) {
      await _send('DELETE', Uri.parse('$_api/files/$id'));
    }
  }

  // --- Helpers -----------------------------------------------------------------

  Future<List<String>> _idsFor(String name) async {
    final safe = name.replaceAll(r'\', r'\\').replaceAll("'", r"\'");
    final uri = Uri.parse('$_api/files').replace(queryParameters: {
      'spaces': _folder,
      'q': "name = '$safe' and trashed = false",
      'fields': 'files(id)',
    });
    final json = _json(await _send('GET', uri));
    return [for (final f in (json['files'] as List? ?? const [])) (f as Map)['id'] as String];
  }

  Future<void> _createMultipart(String name, Uint8List bytes) async {
    const boundary = 'valey-backup-boundary-7f3a';
    final meta = jsonEncode({'name': name, 'parents': [_folder]});
    final body = BytesBuilder()
      ..add(utf8.encode('--$boundary\r\nContent-Type: application/json; charset=UTF-8\r\n\r\n$meta\r\n'))
      ..add(utf8.encode('--$boundary\r\nContent-Type: application/octet-stream\r\n\r\n'))
      ..add(bytes)
      ..add(utf8.encode('\r\n--$boundary--'));
    await _send(
      'POST',
      Uri.parse('$_upload/files').replace(queryParameters: {'uploadType': 'multipart', 'fields': 'id'}),
      body: body.toBytes(),
      contentType: 'multipart/related; boundary=$boundary',
    );
  }

  Future<void> _uploadResumable(String name, Uint8List bytes, {String? existingId}) async {
    final start = existingId == null
        ? Uri.parse('$_upload/files').replace(queryParameters: {'uploadType': 'resumable'})
        : Uri.parse('$_upload/files/$existingId').replace(queryParameters: {'uploadType': 'resumable'});
    final meta = existingId == null ? {'name': name, 'parents': [_folder]} : <String, Object>{};
    final started = await _send(
      existingId == null ? 'POST' : 'PATCH',
      start,
      body: Uint8List.fromList(utf8.encode(jsonEncode(meta))),
      contentType: 'application/json; charset=UTF-8',
      extraHeaders: {'X-Upload-Content-Type': 'application/octet-stream'},
    );
    final location = started.headers['location'];
    if (location == null) throw const BackupException('Google Drive didn\'t accept the upload. Try again later.');
    await _send('PUT', Uri.parse(location), body: bytes, contentType: 'application/octet-stream');
  }

  Future<http.Response> _send(
    String method,
    Uri uri, {
    Uint8List? body,
    String? contentType,
    Map<String, String> extraHeaders = const {},
  }) async {
    final h = {
      ...await headers(),
      ...extraHeaders,
      'Content-Type': ?contentType,
    };
    try {
      final request = http.Request(method, uri)..headers.addAll(h);
      if (body != null) request.bodyBytes = body;
      final response = await http.Response.fromStream(await _client.send(request).timeout(_timeout));
      _check(response);
      return response;
    } on SocketException {
      throw const BackupException('No internet connection.');
    } on http.ClientException {
      throw const BackupException('No internet connection.');
    } on TimeoutException {
      throw const BackupException('Google Drive took too long to answer. Try again later.');
    }
  }

  static Map<String, dynamic> _json(http.Response r) => jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;

  /// Turns Google's error answers into something a person can act on.
  static void _check(http.Response r) {
    final code = r.statusCode;
    if (code >= 200 && code < 300) return;
    if (code == 401) {
      throw const BackupException('Your Google sign-in has expired. Sign in again.', needsSignIn: true);
    }
    if (code == 403) {
      final text = utf8.decode(r.bodyBytes, allowMalformed: true);
      if (text.contains('storageQuotaExceeded') || text.contains('quota')) {
        throw const BackupException('Your Google Drive is full. Free up some space and try again.');
      }
      throw const BackupException(
        'Google didn\'t allow Valey to use Drive. Sign in again and allow access to its app data.',
        needsSignIn: true,
      );
    }
    if (code == 404) throw const BackupException('Not found in the backup.');
    if (code == 429 || code >= 500) {
      throw const BackupException('Google Drive is busy. Try again in a little while.');
    }
    throw BackupException('Google Drive returned an error ($code).');
  }
}
