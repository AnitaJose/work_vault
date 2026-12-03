import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:work_vault/data/vault_database.dart';

// Dummy values only.
const _password = 'dummy-master-pw';
const _secretValue = 'dummy-secret-value-12345';

void main() {
  late Directory tmp;
  late String path;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('vault_test_');
    path = p.join(tmp.path, 'test.vault');
  });

  tearDown(() => tmp.deleteSync(recursive: true));

  void writeDummy(VaultDatabase v) {
    v.db.execute('CREATE TABLE t (v TEXT);');
    v.db.execute('INSERT INTO t VALUES (?);', [_secretValue]);
  }

  test('create, close, reopen with right password and read data back', () {
    final v = VaultDatabase.create(path, _password);
    writeDummy(v);
    v.close();

    final again = VaultDatabase.open(path, _password);
    expect(again.db.select('SELECT v FROM t;').first['v'], _secretValue);
    again.close();
  });

  test('wrong password throws WrongPasswordException', () {
    VaultDatabase.create(path, _password).close();
    expect(
      () => VaultDatabase.open(path, 'dummy-wrong-pw'),
      throwsA(isA<WrongPasswordException>()),
    );
  });

  test('password containing quotes works', () {
    const odd = 'pa\'ss"w\'\'ord;--';
    final v = VaultDatabase.create(path, odd);
    writeDummy(v);
    v.close();
    VaultDatabase.open(path, odd).close();
    expect(() => VaultDatabase.open(path, 'pa'),
        throwsA(isA<WrongPasswordException>()));
  });

  test('cipher pragma returns a value and foreign keys are on', () {
    final v = VaultDatabase.create(path, _password);
    expect(v.db.select('PRAGMA cipher;').first.values.first, isNotNull);
    expect(v.db.select('PRAGMA foreign_keys;').first.values.first, 1);
    v.close();
  });

  test('file is encrypted: no SQLite header, no plaintext values', () {
    final v = VaultDatabase.create(path, _password);
    writeDummy(v);
    v.close();

    final bytes = File(path).readAsBytesSync();
    expect(bytes.length, greaterThan(16));
    expect(latin1.decode(bytes.sublist(0, 16)), isNot(startsWith('SQLite format 3')));
    expect(latin1.decode(bytes).contains(_secretValue), isFalse);
  });

  test('create refuses to overwrite an existing file', () {
    VaultDatabase.create(path, _password).close();
    expect(() => VaultDatabase.create(path, _password), throwsStateError);
  });
}
