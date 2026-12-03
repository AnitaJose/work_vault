// Database structure and upgrade steps. Pure Dart (no Flutter imports).
//
// [schemaV2] must stay identical to schema.sql in the project root; a test
// checks this so the two cannot drift apart.
import 'package:sqlite3/sqlite3.dart';

/// The newest structure version this app knows. Stored in PRAGMA user_version.
const latestSchemaVersion = 2;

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
const migrations = <int, String>{2: schemaV2};

/// Brings [db] up to [latestSchemaVersion]. Each step runs in a transaction,
/// so a failing step leaves the database exactly as it was.
void migrate(Database db) {
  var version = db.select('PRAGMA user_version;').first.values.first as int;
  if (version > latestSchemaVersion) throw UnsupportedVersionException(version);
  while (version < latestSchemaVersion) {
    final next = version + 1;
    final sql = migrations[next];
    if (sql != null) {
      db.execute('BEGIN;');
      try {
        db.execute(sql);
        db.execute('PRAGMA user_version = $next;');
        db.execute('COMMIT;');
      } catch (_) {
        db.execute('ROLLBACK;');
        rethrow;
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
