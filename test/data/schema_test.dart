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

  group('version 3 (custom types)', () {
    // Builds a version-2 vault holding dummy rows in every table that points
    // at entries, to prove the table rebuild keeps all of it.
    Database v2WithData() {
      final db = sqlite3.openInMemory()
        ..execute('PRAGMA foreign_keys = ON;')
        ..execute('PRAGMA user_version = 1;');
      db.execute(schemaV2);
      db.execute('PRAGMA user_version = 2;');
      db.execute("INSERT INTO projects (id, name) VALUES (1, 'Demo Project A');");
      db.execute("INSERT INTO entries (id, type, title, project_id, host) "
          "VALUES (1, 'server', 'Demo Server', 1, 'demo.example.test');");
      db.execute("INSERT INTO entries (id, type, title) "
          "VALUES (2, 'error_fix', 'Demo Fix');");
      db.execute("INSERT INTO logins (entry_id, label, secret) "
          "VALUES (1, 'root', 'dummy-secret');");
      db.execute("INSERT INTO commands (entry_id, command) "
          "VALUES (2, 'echo demo');");
      db.execute("INSERT INTO tags (id, name) VALUES (1, 'demo');");
      db.execute('INSERT INTO entry_tags VALUES (1, 1);');
      db.execute('INSERT INTO entry_links VALUES (2, 1);');
      db.execute("INSERT INTO search_index (rowid, title, content) "
          "VALUES (1, 'Demo Server', 'demo.example.test');");
      return db;
    }

    int count(Database db, String table) =>
        db.select('SELECT count(*) AS n FROM $table;').first['n'] as int;

    test('upgrading from version 2 keeps every row', () {
      final db = v2WithData();
      migrate(db);
      expect(db.select('PRAGMA user_version;').first.values.first, 3);
      expect(count(db, 'entries'), 2);
      expect(count(db, 'logins'), 1);
      expect(count(db, 'commands'), 1);
      expect(count(db, 'entry_tags'), 1);
      expect(count(db, 'entry_links'), 1);
      expect(db.select('SELECT host FROM entries WHERE id = 1;').first['host'],
          'demo.example.test');
      expect(
          db.select("SELECT rowid FROM search_index "
              "WHERE search_index MATCH '\"demo\"*';").length,
          1);
      expect(db.select('PRAGMA foreign_key_check;'), isEmpty);
      // Foreign keys are switched back on afterwards.
      expect(db.select('PRAGMA foreign_keys;').first.values.first, 1);
      db.close();
    });

    test('deleting an entry still cleans the search index', () {
      final db = v2WithData();
      migrate(db);
      db.execute('DELETE FROM entries WHERE id = 1;');
      expect(count(db, 'search_index'), 0);
      expect(count(db, 'logins'), 0); // cascade still works
      db.close();
    });

    test('custom entries must name a custom type, others must not', () {
      final db = v2WithData();
      migrate(db);
      db.execute("INSERT INTO custom_types (id, name) VALUES (1, 'Demo Type');");
      db.execute("INSERT INTO entries (type, title, custom_type_id) "
          "VALUES ('custom', 'ok', 1);");
      expect(
          () => db.execute("INSERT INTO entries (type, title) "
              "VALUES ('custom', 'no type');"),
          throwsA(isA<SqliteException>()));
      expect(
          () => db.execute("INSERT INTO entries (type, title, custom_type_id) "
              "VALUES ('note', 'wrong', 1);"),
          throwsA(isA<SqliteException>()));
      db.close();
    });

    test('a type that entries use cannot be deleted; its fields cascade', () {
      final db = v2WithData();
      migrate(db);
      db.execute("INSERT INTO custom_types (id, name) VALUES (1, 'Demo Type');");
      db.execute("INSERT INTO custom_fields (id, type_id, label, kind) "
          "VALUES (1, 1, 'Code', 'secret');");
      db.execute("INSERT INTO entries (id, type, title, custom_type_id) "
          "VALUES (9, 'custom', 'x', 1);");
      db.execute("INSERT INTO entry_field_values VALUES (9, 1, 'dummy');");
      expect(() => db.execute('DELETE FROM custom_types WHERE id = 1;'),
          throwsA(isA<SqliteException>()));
      db.execute('DELETE FROM entries WHERE id = 9;');
      expect(count(db, 'entry_field_values'), 0);
      db.execute('DELETE FROM custom_types WHERE id = 1;');
      expect(count(db, 'custom_fields'), 0);
      db.close();
    });

    test('field kinds are restricted', () {
      final db = sqlite3.openInMemory()..execute('PRAGMA user_version = 1;');
      migrate(db);
      db.execute("INSERT INTO custom_types (id, name) VALUES (1, 'Demo Type');");
      expect(
          () => db.execute("INSERT INTO custom_fields (type_id, label, kind) "
              "VALUES (1, 'x', 'nope');"),
          throwsA(isA<SqliteException>()));
      db.close();
    });

    test('a failing version-3 step rolls back and restores foreign keys', () {
      final db = v2WithData()
        ..execute('CREATE TABLE custom_types (x);'); // makes the step fail
      expect(() => migrate(db), throwsA(isA<SqliteException>()));
      expect(db.select('PRAGMA user_version;').first.values.first, 2);
      expect(count(db, 'entries'), 2);
      expect(db.select('PRAGMA foreign_keys;').first.values.first, 1);
      db.close();
    });
  });
}
