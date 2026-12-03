import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';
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

  group('custom types', () {
    const wifiSecret = 'dummy-wifi-secret-9191';

    test('survive backup and restore, with values and search', () {
      final repo = VaultRepository(vault.db);
      final typeId = repo.saveCustomType(const CustomType(name: 'Wi-Fi', fields: [
        CustomField(label: 'SSID', kind: FieldKind.text),
        CustomField(label: 'Password', kind: FieldKind.secret),
      ]));
      final f = repo.getCustomType(typeId)!.fields;
      repo.saveEntry(Entry(
        type: EntryType.custom,
        customTypeId: typeId,
        title: 'Demo wifi',
        fieldValues: {f[0].id!: 'DummyNet', f[1].id!: wifiSecret},
      ));

      final dir = p.join(tmp.path, 'backups');
      final backup = createBackup(vault, dir);
      vault.close();

      // The backup file is encrypted too.
      final text = latin1.decode(File(backup).readAsBytesSync());
      for (final v in [wifiSecret, 'DummyNet', 'Demo wifi']) {
        expect(text.contains(v), isFalse, reason: v);
      }

      final fresh = p.join(tmp.path, 'fresh', 'v.vault');
      commitRestore(fresh, prepareRestore(fresh, backup, _pw));
      final back = VaultDatabase.open(fresh, _pw);
      final r = VaultRepository(back.db);
      final t = r.listCustomTypes().single;
      expect(t.name, 'Wi-Fi');
      expect(t.fields.map((x) => x.kind), [FieldKind.text, FieldKind.secret]);
      final e = r.getEntry(r.listEntries(customTypeId: t.id).single.id)!;
      expect(e.fieldValues.values, containsAll(['DummyNet', wifiSecret]));
      expect(r.search('DummyNet').length, 1);
      expect(r.search(wifiSecret), isEmpty);
      back.close();
    });

    test('a backup made by the previous app version is upgraded on restore',
        () {
      // Build a version-2 vault by hand (before custom types existed).
      final old = p.join(tmp.path, 'old-${DateTime.now().microsecondsSinceEpoch}.vault');
      final db = sqlite3.open(old);
      db.execute("PRAGMA key = '$_otherPw';");
      db.execute(schemaV2);
      db.execute("INSERT INTO entries (type, title, host) "
          "VALUES ('server', 'From old backup', '192.0.2.60');");
      db.execute("INSERT INTO logins (entry_id, label, secret) "
          "VALUES (1, 'root', 'dummy-old-secret');");
      db.execute('PRAGMA user_version = 2;');
      db.close();
      vault.close();

      final prepared = prepareRestore(vaultPath, old, _otherPw);
      commitRestore(vaultPath, prepared);

      final v = VaultDatabase.open(vaultPath, _otherPw);
      expect(v.db.select('PRAGMA user_version;').first.values.first,
          latestSchemaVersion);
      final r = VaultRepository(v.db);
      final e = r.getEntry(r.listEntries().single.id)!;
      expect(e.title, 'From old backup');
      expect(e.logins.single.secret, 'dummy-old-secret');
      expect(r.listCustomTypes(), isEmpty);
      v.close();
    });
  });
}


extension _Let<T> on T {
  void let(void Function(T) f) => f(this);
}
