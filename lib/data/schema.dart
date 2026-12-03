// Database structure and upgrade steps. Pure Dart (no Flutter imports).
//
// [schemaV2] must stay identical to schema.sql in the project root; a test
// checks this so the two cannot drift apart. [schemaV3] is an upgrade step
// applied on top of it (custom entry types).
import 'package:sqlite3/sqlite3.dart';

/// The newest structure version this app knows. Stored in PRAGMA user_version.
const latestSchemaVersion = 3;

/// Thrown when a vault was made by a newer app than this one.
class UnsupportedVersionException implements Exception {
  UnsupportedVersionException(this.found);
  final int found;
  @override
  String toString() =>
      'UnsupportedVersionException: vault version $found is newer than '
      'this app supports ($latestSchemaVersion)';
}

/// version number -> SQL that upgrades from (version - 1) to that version.
/// Version 1 is "empty vault" (see VaultDatabase.create), so it has no step.
const migrations = <int, String>{2: schemaV2, 3: schemaV3};

/// Brings [db] up to [latestSchemaVersion]. Each step runs in a transaction,
/// so a failing step leaves the database exactly as it was.
///
/// Foreign keys are switched off around a step (SQLite ignores that pragma
/// inside a transaction), because rebuilding a table with DROP TABLE would
/// otherwise cascade-delete rows in the tables that point to it. Before the
/// step is committed we run `foreign_key_check`, so a step that leaves a
/// dangling reference is rolled back too.
void migrate(Database db) {
  var version = db.select('PRAGMA user_version;').first.values.first as int;
  if (version > latestSchemaVersion) throw UnsupportedVersionException(version);
  while (version < latestSchemaVersion) {
    final next = version + 1;
    final sql = migrations[next];
    if (sql != null) {
      final fkWasOn = db.select('PRAGMA foreign_keys;').first.values.first == 1;
      if (fkWasOn) db.execute('PRAGMA foreign_keys = OFF;');
      try {
        db.execute('BEGIN;');
        try {
          db.execute(sql);
          if (db.select('PRAGMA foreign_key_check;').isNotEmpty) {
            throw StateError('Migration $next left broken references');
          }
          db.execute('PRAGMA user_version = $next;');
          db.execute('COMMIT;');
        } catch (_) {
          db.execute('ROLLBACK;');
          rethrow;
        }
      } finally {
        if (fkWasOn) db.execute('PRAGMA foreign_keys = ON;');
      }
    } else {
      db.execute('PRAGMA user_version = $next;');
    }
    version = next;
  }
}

const schemaV2 = r'''
CREATE TABLE projects (id INTEGER PRIMARY KEY, name TEXT NOT NULL UNIQUE);

CREATE TABLE entries (
  id          INTEGER PRIMARY KEY,
  type        TEXT NOT NULL CHECK (type IN ('server','service','error_fix','command','link','note')),
  title       TEXT NOT NULL,
  project_id  INTEGER REFERENCES projects(id) ON DELETE SET NULL,
  host        TEXT,  -- server
  url         TEXT,  -- server, service, link
  symptom     TEXT,  -- error_fix
  steps       TEXT,  -- error_fix
  body        TEXT,  -- notes / description / what a command does
  created_at  TEXT NOT NULL DEFAULT (datetime('now')),
  updated_at  TEXT NOT NULL DEFAULT (datetime('now'))
);

CREATE TABLE logins (
  id       INTEGER PRIMARY KEY,
  entry_id INTEGER NOT NULL REFERENCES entries(id) ON DELETE CASCADE,
  label    TEXT NOT NULL,
  username TEXT,
  secret   TEXT,  -- password or key; never indexed
  remark   TEXT
);

CREATE TABLE commands (
  id       INTEGER PRIMARY KEY,
  entry_id INTEGER NOT NULL REFERENCES entries(id) ON DELETE CASCADE,
  label    TEXT,
  command  TEXT NOT NULL,
  position INTEGER NOT NULL DEFAULT 0
);

CREATE TABLE tags (id INTEGER PRIMARY KEY, name TEXT NOT NULL UNIQUE COLLATE NOCASE);

CREATE TABLE entry_tags (
  entry_id INTEGER NOT NULL REFERENCES entries(id) ON DELETE CASCADE,
  tag_id   INTEGER NOT NULL REFERENCES tags(id) ON DELETE CASCADE,
  PRIMARY KEY (entry_id, tag_id)
);

-- e.g. an error fix pointing to its server
CREATE TABLE entry_links (
  from_id INTEGER NOT NULL REFERENCES entries(id) ON DELETE CASCADE,
  to_id   INTEGER NOT NULL REFERENCES entries(id) ON DELETE CASCADE,
  PRIMARY KEY (from_id, to_id)
);

CREATE VIRTUAL TABLE search_index USING fts5(title, content);

CREATE TRIGGER entries_delete AFTER DELETE ON entries BEGIN
  DELETE FROM search_index WHERE rowid = old.id;
END;
''';

/// Version 3: user-defined entry types.
///
/// `entries` is rebuilt (SQLite cannot change a CHECK in place): the type list
/// gains 'custom', and `custom_type_id` says which custom type an entry uses.
/// Ids are copied unchanged, so search_index rowids stay valid.
const schemaV3 = r'''
CREATE TABLE custom_types (
  id       INTEGER PRIMARY KEY,
  name     TEXT NOT NULL UNIQUE COLLATE NOCASE,
  icon     TEXT NOT NULL DEFAULT 'article',
  position INTEGER NOT NULL DEFAULT 0
);

CREATE TABLE custom_fields (
  id       INTEGER PRIMARY KEY,
  type_id  INTEGER NOT NULL REFERENCES custom_types(id) ON DELETE CASCADE,
  label    TEXT NOT NULL,
  kind     TEXT NOT NULL CHECK (kind IN ('text','multiline','secret','url')),
  position INTEGER NOT NULL DEFAULT 0
);

CREATE TABLE entries_new (
  id             INTEGER PRIMARY KEY,
  type           TEXT NOT NULL CHECK (type IN ('server','service','error_fix','command','link','note','custom')),
  title          TEXT NOT NULL,
  project_id     INTEGER REFERENCES projects(id) ON DELETE SET NULL,
  host           TEXT,
  url            TEXT,
  symptom        TEXT,
  steps          TEXT,
  body           TEXT,
  created_at     TEXT NOT NULL DEFAULT (datetime('now')),
  updated_at     TEXT NOT NULL DEFAULT (datetime('now')),
  custom_type_id INTEGER REFERENCES custom_types(id) ON DELETE RESTRICT,
  CHECK ((type = 'custom') = (custom_type_id IS NOT NULL))
);

INSERT INTO entries_new
  (id, type, title, project_id, host, url, symptom, steps, body, created_at, updated_at)
SELECT id, type, title, project_id, host, url, symptom, steps, body, created_at, updated_at
FROM entries;

DROP TABLE entries;
ALTER TABLE entries_new RENAME TO entries;

CREATE TRIGGER entries_delete AFTER DELETE ON entries BEGIN
  DELETE FROM search_index WHERE rowid = old.id;
END;

CREATE TABLE entry_field_values (
  entry_id INTEGER NOT NULL REFERENCES entries(id) ON DELETE CASCADE,
  field_id INTEGER NOT NULL REFERENCES custom_fields(id) ON DELETE CASCADE,
  value    TEXT,  -- may be a secret; never indexed when the field kind is secret
  PRIMARY KEY (entry_id, field_id)
);
''';
