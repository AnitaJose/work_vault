// Backup and restore of the encrypted vault file. Pure Dart.
//
// A backup is a byte-for-byte copy of the encrypted file, so it is protected
// by the same master password and is never decrypted here.
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';

import 'vault_database.dart';

class BackupException implements Exception {
  BackupException(this.message);
  final String message;
  @override
  String toString() => 'BackupException: $message';
}

/// e.g. work_vault-2026-12-03_14-30-59.vault
String backupFileName(DateTime t) {
  String two(int n) => n.toString().padLeft(2, '0');
  return 'work_vault-${t.year}-${two(t.month)}-${two(t.day)}'
      '_${two(t.hour)}-${two(t.minute)}-${two(t.second)}.vault';
}

/// Copies the open vault into [destDir] and returns the new file's path.
///
/// Safety: a write lock (`BEGIN IMMEDIATE`) is held while copying, so nothing
/// can change the file mid-copy. The copy goes to a temporary name and is
/// only renamed into place once it is complete and checked, so a backup is
/// never half-written. If anything fails, nothing is left behind.
String createBackup(VaultDatabase vault, String destDir, {DateTime? now}) {
  final dest = p.join(destDir, backupFileName(now ?? DateTime.now()));
  final tmp = '$dest.tmp';
  if (File(dest).existsSync()) {
    throw BackupException('A backup with that name already exists.');
  }
  Directory(destDir).createSync(recursive: true);

  try {
    try {
      vault.db.execute('BEGIN IMMEDIATE;');
    } on SqliteException {
      // Fails if a write is in progress (here or in another connection).
      throw BackupException(
          'The vault is busy saving. Try again in a moment.');
    }
    try {
      File(vault.path).copySync(tmp);
    } finally {
      vault.db.execute('ROLLBACK;'); // we changed nothing; just release it
    }

    // Check the copy before it counts as a backup.
    final copy = File(tmp);
    final length = copy.lengthSync();
    if (length == 0 || length != File(vault.path).lengthSync()) {
      throw BackupException('The backup copy is incomplete.');
    }
    if (_looksUnencrypted(copy)) {
      throw BackupException('The backup is not encrypted. Refusing to keep it.');
    }
    copy.renameSync(dest);
    return dest;
  } catch (_) {
    final t = File(tmp);
    if (t.existsSync()) t.deleteSync();
    rethrow;
  }
}

bool _looksUnencrypted(File f) {
  final raf = f.openSync();
  try {
    final head = raf.readSync(15);
    return String.fromCharCodes(head) == 'SQLite format 3';
  } finally {
    raf.closeSync();
  }
}

/// Backup files in [dir], newest first (the names sort by date).
List<String> listBackups(String dir) {
  final d = Directory(dir);
  if (!d.existsSync()) return const [];
  final names = [
    for (final e in d.listSync())
      if (e is File && p.extension(e.path) == '.vault') e.path,
  ]..sort((a, b) => b.compareTo(a));
  return names;
}

String _restoreTmp(String vaultPath) => '$vaultPath.restore-tmp';

/// Step 1 of a restore. Checks that [backupPath] opens with [password] and
/// returns the path of a verified copy, ready for [commitRestore].
/// Changes nothing else: on any error the current vault is untouched.
/// Throws [WrongPasswordException], [UnsupportedVersionException] or
/// [BackupException].
String prepareRestore(String vaultPath, String backupPath, String password) {
  final backup = File(backupPath);
  if (!backup.existsSync()) {
    throw BackupException('No file at that path.');
  }
  if (p.canonicalize(backupPath) == p.canonicalize(vaultPath)) {
    throw BackupException('That is the current vault, not a backup.');
  }
  final tmp = _restoreTmp(vaultPath);
  _deleteIfExists(tmp);
  _deleteIfExists('$tmp-journal');
  try {
    Directory(p.dirname(vaultPath)).createSync(recursive: true);
    backup.copySync(tmp);
    // Opening proves the password is right and brings the structure up to
    // date if the backup is from an older app version.
    VaultDatabase.open(tmp, password).close();
    return tmp;
  } catch (_) {
    _deleteIfExists(tmp);
    _deleteIfExists('$tmp-journal');
    rethrow;
  }
}

/// Step 2: swaps the verified copy in. The vault must be closed first.
/// The old vault is kept next to it as `<vault>.before-restore`.
void commitRestore(String vaultPath, String preparedPath) {
  final before = '$vaultPath.before-restore';
  final current = File(vaultPath);
  // A leftover journal from the old file must never meet the new file.
  _deleteIfExists('$vaultPath-journal');
  if (current.existsSync()) {
    _deleteIfExists(before);
    current.renameSync(before);
  }
  try {
    File(preparedPath).renameSync(vaultPath);
  } catch (_) {
    if (File(before).existsSync()) File(before).renameSync(vaultPath);
    rethrow;
  }
}

void _deleteIfExists(String path) {
  final f = File(path);
  if (f.existsSync()) f.deleteSync();
}
