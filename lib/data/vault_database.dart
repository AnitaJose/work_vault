// Encrypted database access. Pure Dart: no Flutter imports, so mobile can reuse it.
import 'dart:io';

import 'package:sqlite3/sqlite3.dart';

import 'schema.dart';

/// The master password did not unlock the file (or the file is not a vault).
class WrongPasswordException implements Exception {
  @override
  String toString() => 'WrongPasswordException: wrong password or not a vault file';
}

/// The encryption library is not active, so we refuse to continue
/// (otherwise we might silently write an unencrypted file).
class CipherUnavailableException implements Exception {
  @override
  String toString() => 'CipherUnavailableException: encryption is not available';
}

class VaultDatabase {
  VaultDatabase._(this.db, this.path);

  /// The vault file on disk (needed for backups).
  final String path;

  /// The raw connection. Later milestones add a proper data layer on top.
  final Database db;

  /// Creates a NEW encrypted vault. Refuses to touch an existing file.
  static VaultDatabase create(String path, String password) {
    if (File(path).existsSync()) {
      throw StateError('A file already exists at $path');
    }
    return _openWithKey(path, password, mustExist: false);
  }

  /// Opens an existing vault. Throws [WrongPasswordException] on a bad password.
  static VaultDatabase open(String path, String password) {
    if (!File(path).existsSync()) {
      throw StateError('No vault file at $path');
    }
    return _openWithKey(path, password, mustExist: true);
  }

  static VaultDatabase _openWithKey(
    String path,
    String password, {
    required bool mustExist,
  }) {
    if (password.isEmpty || password.contains('\u0000')) {
      throw ArgumentError('Invalid master password');
    }
    final db = sqlite3.open(
      path,
      mode: mustExist ? OpenMode.readWrite : OpenMode.readWriteCreate,
    );
    try {
      // 1. Apply the key. Single quotes are doubled so the password can't
      //    break out of the SQL string.
      final escaped = password.replaceAll("'", "''");
      db.execute("PRAGMA key = '$escaped';");

      // 2. The cipher pragma must return a value, otherwise the encrypted
      //    build is not in use. Stop rather than continue unencrypted.
      final cipher = db.select('PRAGMA cipher;');
      if (cipher.isEmpty || cipher.first.values.first == null) {
        throw CipherUnavailableException();
      }

      // 3. Reading sqlite_master fails with a wrong key. For a brand-new file
      //    this also forces the header to be written, so it is encrypted.
      try {
        db.select('SELECT count(*) FROM sqlite_master;');
      } on SqliteException {
        throw WrongPasswordException();
      }

      db.execute('PRAGMA foreign_keys = ON;');

      // A new file stays 0 bytes until something is written, and an empty
      // file accepts ANY password. Setting user_version = 1 ("empty vault")
      // writes the encrypted header right away.
      if (!mustExist) db.execute('PRAGMA user_version = 1;');

      // Bring the structure up to date (creates the tables on a new vault).
      migrate(db);
      return VaultDatabase._(db, path);
    } catch (_) {
      db.close();
      rethrow;
    }
  }

  void close() => db.close();
}
