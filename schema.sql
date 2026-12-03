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
