import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:valey/core/backup/backup_storage.dart';
import 'package:valey/core/backup/drive_backup_storage.dart';

/// A tiny fake of the parts of Google Drive the backup uses.
class FakeDrive {
  final files = <String, ({String name, Uint8List bytes})>{};
  final requests = <http.Request>[];
  int _next = 1;
  int pageSize = 1000;
  int? failWith;
  Object? throwOnSend;

  Future<http.Response> handle(http.Request r) async {
    requests.add(r);
    if (throwOnSend != null) throw throwOnSend!;
    if (failWith != null) return http.Response('{"error":{"errors":[{"reason":"storageQuotaExceeded"}]}}', failWith!);
    final path = r.url.path;
    final q = r.url.queryParameters;

    if (r.method == 'GET' && path == '/drive/v3/files') {
      var matches = files.entries.toList();
      final query = q['q'];
      if (query != null) {
        final name = RegExp(r"name = '((?:[^'\\]|\\.)*)'").firstMatch(query)!.group(1)!.replaceAll(r"\'", "'").replaceAll(r'\\', r'\');
        matches = matches.where((e) => e.value.name == name).toList();
      }
      final start = int.tryParse(q['pageToken'] ?? '') ?? 0;
      final page = matches.skip(start).take(pageSize).toList();
      final more = start + page.length < matches.length;
      return http.Response(
        jsonEncode({
          'files': [
            for (final e in page) {'id': e.key, 'name': e.value.name, 'size': '${e.value.bytes.length}', 'modifiedTime': '2026-11-27T10:00:00.000Z'},
          ],
          if (more) 'nextPageToken': '${start + page.length}',
        }),
        200,
      );
    }
    if (r.method == 'POST' && path == '/upload/drive/v3/files' && q['uploadType'] == 'multipart') {
      final body = r.bodyBytes;
      final text = latin1.decode(body);
      final meta = jsonDecode(RegExp(r'\r\n\r\n(\{.*?\})\r\n--').firstMatch(text)!.group(1)!) as Map<String, dynamic>;
      final marker = 'Content-Type: application/octet-stream\r\n\r\n';
      final from = text.indexOf(marker) + marker.length;
      final to = text.lastIndexOf('\r\n--valey-backup-boundary');
      final id = 'file${_next++}';
      files[id] = (name: meta['name'] as String, bytes: Uint8List.fromList(body.sublist(from, to)));
      return http.Response(jsonEncode({'id': id}), 200);
    }
    if (r.method == 'POST' && path == '/upload/drive/v3/files' && q['uploadType'] == 'resumable') {
      final meta = jsonDecode(r.body) as Map<String, dynamic>;
      final id = 'file${_next++}';
      files[id] = (name: meta['name'] as String, bytes: Uint8List(0));
      return http.Response('', 200, headers: {'location': 'https://upload.example/session/$id'});
    }
    if (r.method == 'PATCH' && path.startsWith('/upload/drive/v3/files/') && q['uploadType'] == 'media') {
      final id = path.split('/').last;
      files[id] = (name: files[id]!.name, bytes: r.bodyBytes);
      return http.Response('{}', 200);
    }
    if (r.method == 'PUT' && r.url.host == 'upload.example') {
      final id = r.url.path.split('/').last;
      files[id] = (name: files[id]!.name, bytes: r.bodyBytes);
      return http.Response('{}', 200);
    }
    if (r.method == 'GET' && path.startsWith('/drive/v3/files/') && q['alt'] == 'media') {
      final f = files[path.split('/').last];
      return f == null ? http.Response('', 404) : http.Response.bytes(f.bytes, 200);
    }
    if (r.method == 'DELETE' && path.startsWith('/drive/v3/files/')) {
      files.remove(path.split('/').last);
      return http.Response('', 204);
    }
    return http.Response('unexpected ${r.method} $path', 500);
  }
}

void main() {
  late FakeDrive drive;
  late DriveBackupStorage storage;

  setUp(() {
    drive = FakeDrive();
    storage = DriveBackupStorage(
      headers: () async => {'Authorization': 'Bearer test-token'},
      client: MockClient((r) => drive.handle(r)),
    );
  });

  Uint8List bytes(int n) => Uint8List.fromList(List.generate(n, (i) => (i * 7) % 256));

  test('every request is for the private app-data folder and carries the sign-in token', () async {
    await storage.put('a.bin', bytes(10));
    await storage.list();
    await storage.get('a.bin');
    for (final r in drive.requests) {
      expect(r.headers['Authorization'], 'Bearer test-token');
    }
    final listing = drive.requests.firstWhere((r) => r.method == 'GET' && r.url.queryParameters.containsKey('pageSize'));
    expect(listing.url.queryParameters['spaces'], 'appDataFolder');
    final create = drive.requests.firstWhere((r) => r.method == 'POST');
    expect(latin1.decode(create.bodyBytes), contains('"parents":["appDataFolder"]'));
  });

  test('a small file is stored and read back byte for byte', () async {
    final data = bytes(3000);
    await storage.put('doc-1.enc', data);
    expect(await storage.get('doc-1.enc'), data);
  });

  test('putting the same name again replaces it instead of making a copy', () async {
    await storage.put('x', bytes(10));
    await storage.put('x', bytes(20));
    expect(drive.files, hasLength(1));
    expect(drive.files.values.single.bytes, bytes(20));
  });

  test('duplicate files with one name are cleaned up', () async {
    drive.files['d1'] = (name: 'dup', bytes: bytes(1));
    drive.files['d2'] = (name: 'dup', bytes: bytes(2));
    await storage.put('dup', bytes(5));
    expect(drive.files, hasLength(1));
  });

  test('a large file goes through Drive\'s resumable upload', () async {
    final big = bytes(DriveBackupStorage.simpleUploadLimit + 1000);
    await storage.put('big.enc', big);
    expect(drive.files.values.single.bytes, big);
    expect(drive.requests.any((r) => r.url.queryParameters['uploadType'] == 'resumable'), isTrue);
    expect(drive.requests.any((r) => r.method == 'PUT'), isTrue);
  });

  test('listing follows every page', () async {
    for (var i = 0; i < 5; i++) {
      drive.files['f$i'] = (name: 'obj-$i', bytes: bytes(i + 1));
    }
    drive.pageSize = 2;
    final all = await storage.list();
    expect(all.map((o) => o.name), unorderedEquals(['obj-0', 'obj-1', 'obj-2', 'obj-3', 'obj-4']));
    expect(all.firstWhere((o) => o.name == 'obj-3').size, 4);
  });

  test('names with quotes are escaped in the search', () async {
    await storage.put("it's.bin", bytes(3));
    expect(await storage.get("it's.bin"), bytes(3));
  });

  test('deleting removes every file with that name, and a missing one is fine', () async {
    drive.files['a'] = (name: 'gone', bytes: bytes(1));
    drive.files['b'] = (name: 'gone', bytes: bytes(1));
    drive.files['c'] = (name: 'stay', bytes: bytes(1));
    await storage.delete('gone');
    expect(drive.files.keys, ['c']);
    await storage.delete('never-existed');
  });

  test('reading something that isn\'t there says so', () async {
    await expectLater(storage.get('nope'), throwsA(isA<BackupException>().having((e) => e.message, 'message', contains('Not found'))));
  });

  group('errors are explained', () {
    test('an expired sign-in asks to sign in again', () async {
      drive.failWith = 401;
      await expectLater(storage.list(), throwsA(isA<BackupException>().having((e) => e.needsSignIn, 'needsSignIn', isTrue)));
    });

    test('a full Drive says so', () async {
      drive.failWith = 403;
      await expectLater(storage.list(), throwsA(isA<BackupException>().having((e) => e.message, 'message', contains('full'))));
    });

    test('Google being busy says so', () async {
      drive.failWith = 503;
      await expectLater(storage.list(), throwsA(isA<BackupException>().having((e) => e.message, 'message', contains('busy'))));
    });

    test('no connection says so', () async {
      drive.throwOnSend = const SocketException('offline');
      await expectLater(storage.list(), throwsA(isA<BackupException>().having((e) => e.message, 'message', contains('internet'))));
    });
  });
}
