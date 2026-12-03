import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:work_vault/data/schema.dart';

void main() {
  test('embedded schema matches schema.sql', () {
    expect(schemaV2, File('schema.sql').readAsStringSync());
  });

  test('migrates an empty version-1 database to the latest version', () {
    final db = sqlite3.openInMemory()..execute('PRAGMA user_version = 1;');
    migrate(db);
    expect(db.select('PRAGMA user_version;').first.values.first,
        latestSchemaVersion);
    final tables = db
        .select("SELECT name FROM sqlite_master WHERE type = 'table';")
        .map((r) => r['name'])
        .toSet();
    expect(tables, containsAll(['entries', 'logins', 'commands', 'tags',
      'entry_tags', 'entry_links', 'projects', 'search_index']));
    migrate(db); // running again changes nothing
    db.close();
  });

  test('refuses a vault from a newer app', () {
    final db = sqlite3.openInMemory()..execute('PRAGMA user_version = 99;');
    expect(() => migrate(db), throwsA(isA<UnsupportedVersionException>()));
    db.close();
  });

  test('a failing step rolls back completely', () {
    final db = sqlite3.openInMemory()
      ..execute('PRAGMA user_version = 1;')
      ..execute('CREATE TABLE entries (x);'); // makes the schema step fail
    expect(() => migrate(db), throwsA(isA<SqliteException>()));
    expect(db.select('PRAGMA user_version;').first.values.first, 1);
    final names = db.select("SELECT name FROM sqlite_master;")
        .map((r) => r['name']).toSet();
    expect(names, isNot(contains('logins')));
    db.close();
  });
}
