import 'dart:typed_data';

/// One stored object in a backup location, such as a Drive file.
class BackupObject {
  const BackupObject({required this.name, required this.size, required this.modified});

  final String name;
  final int size;
  final DateTime modified;
}

/// Where backups live. Google Drive today; a plain folder (for builds without
/// Google services) later. Objects are flat and identified by unique name.
abstract class BackupStorage {
  /// Everything stored.
  Future<List<BackupObject>> list();

  /// Stores [bytes] under [name], replacing any object with that name.
  Future<void> put(String name, Uint8List bytes);

  Future<Uint8List> get(String name);

  /// Removes [name]. Not an error if it's already gone.
  Future<void> delete(String name);
}

/// Something went wrong that the user can be told about in plain words.
class BackupException implements Exception {
  const BackupException(this.message, {this.needsSignIn = false});

  final String message;

  /// The Google account needs to be signed in again.
  final bool needsSignIn;

  @override
  String toString() => 'BackupException: $message';
}
