import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:work_vault/data/backup.dart';
import 'package:work_vault/data/models.dart';
import 'package:work_vault/data/schema.dart';
import 'package:work_vault/data/vault_database.dart';
import 'package:work_vault/data/vault_repository.dart';

// Dummy values only.
const _pw = 'dummy-master-pw';
const _otherPw = 'dummy-backup-pw';
const _secret = 'dummy-backup-secret-4242';

void main() {
  late Directory tmp;
  late String vaultPath;
  late VaultDatabase vault;

  void addEntry(VaultDatabase v, String title, {String? secret}) {
    VaultRepository(v.db).saveEntry(Entry(
      type: EntryType.server,
      title: title,
      host: '192.0.2.50',
      logins: [Login(label: 'root', secret: secret)],
    ));
  }

  /// Makes a separate vault file (with its own password) to use as a backup.
  String makeOther({int? version}) {
    final path = p.join(tmp.path, 'other-${DateTime.now().microsecondsSinceEpoch}.vault');
    final o = VaultDatabase.create(path, _otherPw);
    addEntry(o, 'From backup');
    if (version != null) o.db.execute('PRAGMA user_version = $version;');
    o.close();
    return path;
  }

  List<String> titles(String path, String pw) {
    final v = VaultDatabase.open(path, pw);
    final t = VaultRepository(v.db).listEntries().map((e) => e.title).toList();
    v.close();
    return t;
  }

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('vault_backup_test_');
    vaultPath = p.join(tmp.path, 'v.vault');
    vault = VaultDatabase.create(vaultPath, _pw);
    addEntry(vault, 'Original entry', secret: _secret);
  });

  tearDown(() {
    try {
      vault.close();
    } catch (_) {}
    tmp.deleteSync(recursive: true);
  });

  test('file name format', () {
    expect(backupFileName(DateTime(2026, 1, 2, 3, 4, 5)),
        'work_vault-2026-01-02_03-04-05.vault');
  });

  group('createBackup', () {
    test('makes an encrypted, openable copy with the same data', () {
      final dir = p.join(tmp.path, 'a', 'b'); // does not exist yet
      final path = createBackup(vault, dir, now: DateTime(2026, 1, 2, 3, 4, 5));
      expect(p.basename(path), 'work_vault-2026-01-02_03-04-05.vault');
      expect(Directory(dir).listSync().length, 1); // no .tmp left behind

      final text = latin1.decode(File(path).readAsBytesSync());
      expect(text.startsWith('SQLite format 3'), isFalse);
      for (final v in ['Original entry', '192.0.2.50', _secret]) {
        expect(text.contains(v), isFalse, reason: v);
      }
      expect(titles(path, _pw), ['Original entry']);
      expect(() => VaultDatabase.open(path, 'dummy-wrong-pw'),
          throwsA(isA<WrongPasswordException>()));

      // The live vault keeps working afterwards.
      addEntry(vault, 'After backup');
      expect(VaultRepository(vault.db).listEntries().length, 2);
    });

    test('refuses to overwrite an existing backup', () {
      final dir = p.join(tmp.path, 'bk');
      final t = DateTime(2026, 5, 5, 5, 5, 5);
      createBackup(vault, dir, now: t);
      expect(() => createBackup(vault, dir, now: t),
          throwsA(isA<BackupException>()));
    });

    test('fails cleanly while this connection is mid-transaction', () {
      final dir = p.join(tmp.path, 'bk');
      vault.db.execute('BEGIN;');
      expect(() => createBackup(vault, dir), throwsA(isA<BackupException>()));
      expect(Directory(dir).listSync(), isEmpty);
      vault.db.execute('ROLLBACK;');
      createBackup(vault, dir); // and works once the write is done
      expect(Directory(dir).listSync().length, 1);
    });

    test('fails cleanly while another connection is writing', () {
      final dir = p.join(tmp.path, 'bk');
      final other = VaultDatabase.open(vaultPath, _pw);
      other.db.execute('BEGIN IMMEDIATE;');
      expect(() => createBackup(vault, dir), throwsA(isA<BackupException>()));
      expect(Directory(dir).listSync(), isEmpty);
      other.db.execute('ROLLBACK;');
      other.close();
      createBackup(vault, dir);
      expect(Directory(dir).listSync().length, 1);
    });

    test('listBackups: newest first, only .vault files', () {
      final dir = p.join(tmp.path, 'bk');
      createBackup(vault, dir, now: DateTime(2026, 1, 1, 1, 1, 1));
      createBackup(vault, dir, now: DateTime(2026, 3, 1, 1, 1, 1));
      File(p.join(dir, 'stray.tmp')).writeAsStringSync('x');
      final names = listBackups(dir).map(p.basename).toList();
      expect(names, [
        'work_vault-2026-03-01_01-01-01.vault',
        'work_vault-2026-01-01_01-01-01.vault',
      ]);
      expect(listBackups(p.join(tmp.path, 'nope')), isEmpty);
    });
  });

  group('restore', () {
    late List<int> before;

    setUp(() {
      vault.close();
      before = File(vaultPath).readAsBytesSync();
    });

    void expectUntouched() {
      expect(File(vaultPath).readAsBytesSync(), before);
      expect(File('$vaultPath.restore-tmp').existsSync(), isFalse);
      expect(File('$vaultPath.before-restore').existsSync(), isFalse);
    }

    test('wrong password changes nothing', () {
      final other = makeOther();
      expect(() => prepareRestore(vaultPath, other, 'dummy-wrong-pw'),
          throwsA(isA<WrongPasswordException>()));
      expectUntouched();
    });

    test('a file that is not a vault is rejected', () {
      final junk = p.join(tmp.path, 'junk.vault')
        ..let((f) => File(f).writeAsStringSync('hello, I am not a database' * 50));
      expect(() => prepareRestore(vaultPath, junk, _otherPw),
          throwsA(isA<WrongPasswordException>()));
      expectUntouched();
    });

    test('missing file and "the vault itself" are rejected', () {
      expect(() => prepareRestore(vaultPath, p.join(tmp.path, 'nope'), _pw),
          throwsA(isA<BackupException>()));
      expect(() => prepareRestore(vaultPath, vaultPath, _pw),
          throwsA(isA<BackupException>()));
      expectUntouched();
    });

    test('a backup from a newer app version is rejected', () {
      final newer = makeOther(version: latestSchemaVersion + 5);
      expect(() => prepareRestore(vaultPath, newer, _otherPw),
          throwsA(isA<UnsupportedVersionException>()));
      expectUntouched();
    });

    test('success replaces the vault and keeps the old one', () {
      final other = makeOther();
      final prepared = prepareRestore(vaultPath, other, _otherPw);
      // Nothing has been replaced yet.
      expect(File(vaultPath).readAsBytesSync(), before);
      commitRestore(vaultPath, prepared);

      expect(titles(vaultPath, _otherPw), ['From backup']);
      expect(titles('$vaultPath.before-restore', _pw), ['Original entry']);
      expect(File('$vaultPath.restore-tmp').existsSync(), isFalse);
      expect(() => VaultDatabase.open(vaultPath, _pw),
          throwsA(isA<WrongPasswordException>())); // old password no longer fits
      expect(File(other).existsSync(), isTrue); // the backup itself is kept
    });
  });
}

extension _Let<T> on T {
  void let(void Function(T) f) => f(this);
}
