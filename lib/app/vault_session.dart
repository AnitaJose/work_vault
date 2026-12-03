// Tracks whether the vault is missing, locked or unlocked. The UI listens to it.
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import '../data/backup.dart';
import '../data/vault_database.dart';

enum SessionState { noVault, locked, unlocked }

class VaultSession extends ChangeNotifier {
  VaultSession(this.path)
      : state = File(path).existsSync()
            ? SessionState.locked
            : SessionState.noVault;

  final String path;
  SessionState state;
  VaultDatabase? _vault;

  /// The open database; null unless [state] is unlocked.
  VaultDatabase? get vault => _vault;

  /// First run: creates the vault. The password is only passed through to
  /// the database call; it is never stored here.
  void create(String password) {
    Directory(p.dirname(path)).createSync(recursive: true);
    try {
      _vault = VaultDatabase.create(path, password);
    } catch (_) {
      // Don't leave a half-made file that would later look like a vault.
      final f = File(path);
      if (f.existsSync()) f.deleteSync();
      rethrow;
    }
    _set(SessionState.unlocked);
  }

  /// Throws [WrongPasswordException] if the password is wrong.
  void unlock(String password) {
    _vault = VaultDatabase.open(path, password);
    _set(SessionState.unlocked);
  }

  /// Copies the open vault into [dir]; returns the backup's path.
  String backup(String dir) => createBackup(_vault!, dir);

  /// Replaces the vault with a backup (which has its own password).
  /// Nothing changes unless the backup opens with [backupPassword]. Afterwards
  /// the app is locked, so you unlock with the backup's password.
  void restore(String backupPath, String backupPassword) {
    final prepared = prepareRestore(path, backupPath, backupPassword);
    _vault?.close();
    _vault = null;
    try {
      commitRestore(path, prepared);
    } finally {
      _set(File(path).existsSync() ? SessionState.locked : SessionState.noVault);
    }
  }

  void lock() {
    _vault?.close();
    _vault = null;
    _set(SessionState.locked);
  }

  void _set(SessionState s) {
    state = s;
    notifyListeners();
  }

  @override
  void dispose() {
    _vault?.close();
    super.dispose();
  }
}
