// The only place that runs SQL for entries. Pure Dart (no Flutter imports).
import 'package:sqlite3/sqlite3.dart';

import 'models.dart';

/// A custom-type problem the user can fix (duplicate name, type in use).
/// The message never contains entry contents.
class CustomTypeException implements Exception {
  CustomTypeException(this.message);
  final String message;
  @override
  String toString() => 'CustomTypeException: $message';
}

class VaultRepository {
  VaultRepository(this._db);
  final Database _db;

  /// Runs [body] as one transaction: all of it happens, or none of it.
  T _tx<T>(T Function() body) {
    _db.execute('BEGIN;');
    try {
      final result = body();
      _db.execute('COMMIT;');
      return result;
    } catch (_) {
      _db.execute('ROLLBACK;');
      rethrow;
    }
  }

  // ---------------------------------------------------------------- save

  /// Inserts (id == null) or updates an entry together with its logins,
  /// commands, tags and links, and refreshes its search row, all in one
  /// transaction. Returns the entry id.
  int saveEntry(Entry e) => _tx(() {
        final projectId = _projectId(e.projectName);
        final customId = e.type == EntryType.custom ? e.customTypeId : null;
        if (e.type == EntryType.custom && customId == null) {
          throw ArgumentError('A custom entry needs a custom type');
        }
        int id;
        if (e.id == null) {
          _db.execute(
            'INSERT INTO entries (type, title, project_id, host, url, symptom, '
            'steps, body, custom_type_id) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?);',
            [e.type.dbName, e.title, projectId, e.host, e.url, e.symptom,
              e.steps, e.body, customId],
          );
          id = _db.lastInsertRowId;
        } else {
          id = e.id!;
          _db.execute(
            'UPDATE entries SET type = ?, title = ?, project_id = ?, host = ?, '
            'url = ?, symptom = ?, steps = ?, body = ?, custom_type_id = ?, '
            "updated_at = datetime('now') WHERE id = ?;",
            [e.type.dbName, e.title, projectId, e.host, e.url, e.symptom,
              e.steps, e.body, customId, id],
          );
          if (_db.updatedRows == 0) throw StateError('No entry with id $id');
          // Children are rewritten from scratch.
          _db.execute('DELETE FROM logins WHERE entry_id = ?;', [id]);
          _db.execute('DELETE FROM commands WHERE entry_id = ?;', [id]);
          _db.execute('DELETE FROM entry_tags WHERE entry_id = ?;', [id]);
          _db.execute('DELETE FROM entry_links WHERE from_id = ?;', [id]);
          _db.execute('DELETE FROM entry_field_values WHERE entry_id = ?;', [id]);
        }

        if (customId != null) {
          final allowed = {
            for (final r in _db.select(
                'SELECT id FROM custom_fields WHERE type_id = ?;', [customId]))
              r['id'] as int,
          };
          for (final f in e.fieldValues.entries) {
            // Message holds only an id, never a value (it may be a secret).
            if (!allowed.contains(f.key)) {
              throw ArgumentError('Field ${f.key} is not part of this type');
            }
            if (f.value.isEmpty) continue;
            _db.execute(
              'INSERT INTO entry_field_values (entry_id, field_id, value) '
              'VALUES (?, ?, ?);',
              [id, f.key, f.value],
            );
          }
        }

        for (final l in e.logins) {
          _db.execute(
            'INSERT INTO logins (entry_id, label, username, secret, remark) '
            'VALUES (?, ?, ?, ?, ?);',
            [id, l.label, l.username, l.secret, l.remark],
          );
        }
        for (var i = 0; i < e.commands.length; i++) {
          final c = e.commands[i];
          _db.execute(
            'INSERT INTO commands (entry_id, label, command, position) '
            'VALUES (?, ?, ?, ?);',
            [id, c.label, c.command, i],
          );
        }
        final seen = <String>{};
        for (final raw in e.tags) {
          final name = raw.trim();
          if (name.isEmpty || !seen.add(name.toLowerCase())) continue;
          _db.execute('INSERT OR IGNORE INTO tags (name) VALUES (?);', [name]);
          _db.execute(
            'INSERT INTO entry_tags (entry_id, tag_id) '
            'SELECT ?, id FROM tags WHERE name = ?;',
            [id, name],
          );
        }
        for (final to in e.linkedEntryIds.toSet()) {
          if (to == id) throw ArgumentError('An entry cannot link to itself');
          // Fails (foreign key) if the target does not exist -> rolls back.
          _db.execute(
            'INSERT INTO entry_links (from_id, to_id) VALUES (?, ?);',
            [id, to],
          );
        }

        _reindex(id);
        _deleteUnused();
        return id;
      });

  /// Projects and tags that no entry uses any more are removed, so the
  /// sidebar and suggestions don't collect dead names.
  void _deleteUnused() {
    _db.execute('DELETE FROM projects WHERE id NOT IN '
        '(SELECT project_id FROM entries WHERE project_id IS NOT NULL);');
    _db.execute('DELETE FROM tags WHERE id NOT IN '
        '(SELECT tag_id FROM entry_tags);');
  }

  int? _projectId(String? name) {
    final n = name?.trim();
    if (n == null || n.isEmpty) return null;
    _db.execute('INSERT OR IGNORE INTO projects (name) VALUES (?);', [n]);
    return _db.select('SELECT id FROM projects WHERE name = ?;', [n])
        .first['id'] as int;
  }

  // ---------------------------------------------------------------- read

  Entry? getEntry(int id) => _load(id);

  Entry? _load(int id) {
    final rows = _db.select(
      'SELECT e.*, p.name AS project_name FROM entries e '
      'LEFT JOIN projects p ON p.id = e.project_id WHERE e.id = ?;',
      [id],
    );
    if (rows.isEmpty) return null;
    final r = rows.first;
    return Entry(
      id: id,
      type: EntryType.fromDb(r['type'] as String),
      customTypeId: r['custom_type_id'] as int?,
      fieldValues: {
        for (final v in _db.select(
            'SELECT field_id, value FROM entry_field_values '
            'WHERE entry_id = ?;', [id]))
          if (v['value'] != null) v['field_id'] as int: v['value'] as String,
      },
      title: r['title'] as String,
      projectName: r['project_name'] as String?,
      host: r['host'] as String?,
      url: r['url'] as String?,
      symptom: r['symptom'] as String?,
      steps: r['steps'] as String?,
      body: r['body'] as String?,
      createdAt: _time(r['created_at']),
      updatedAt: _time(r['updated_at']),
      logins: [
        for (final l in _db.select(
            'SELECT * FROM logins WHERE entry_id = ? ORDER BY id;', [id]))
          Login(
            id: l['id'] as int,
            label: l['label'] as String,
            username: l['username'] as String?,
            secret: l['secret'] as String?,
            remark: l['remark'] as String?,
          ),
      ],
      commands: [
        for (final c in _db.select(
            'SELECT * FROM commands WHERE entry_id = ? ORDER BY position, id;',
            [id]))
          CommandItem(
            id: c['id'] as int,
            label: c['label'] as String?,
            command: c['command'] as String,
          ),
      ],
      tags: [
        for (final t in _db.select(
            'SELECT t.name FROM entry_tags et JOIN tags t ON t.id = et.tag_id '
            'WHERE et.entry_id = ? ORDER BY t.name;',
            [id]))
          t['name'] as String,
      ],
      linkedEntryIds: [
        for (final l in _db.select(
            'SELECT to_id FROM entry_links WHERE from_id = ? ORDER BY to_id;',
            [id]))
          l['to_id'] as int,
      ],
    );
  }

  // SQLite's datetime('now') is UTC text like "2026-01-31 08:00:00".
  DateTime? _time(Object? v) =>
      v == null ? null : DateTime.tryParse('${v as String}Z'.replaceFirst(' ', 'T'));

  /// Entries for the list pane, optionally filtered. Sorted by title.
  List<EntrySummary> listEntries({
    EntryType? type,
    int? customTypeId,
    String? projectName,
  }) {
    final where = <String>[];
    final args = <Object?>[];
    if (type != null) {
      where.add('e.type = ?');
      args.add(type.dbName);
    }
    if (customTypeId != null) {
      where.add('e.custom_type_id = ?');
      args.add(customTypeId);
    }
    if (projectName != null) {
      where.add('p.name = ?');
      args.add(projectName);
    }
    return _summaries(
      'SELECT e.id, e.type, e.title, e.custom_type_id, p.name AS project_name '
      'FROM entries e '
      'LEFT JOIN projects p ON p.id = e.project_id '
      '${where.isEmpty ? '' : 'WHERE ${where.join(' AND ')}'} '
      'ORDER BY e.title COLLATE NOCASE, e.id;',
      args,
    );
  }

  List<EntrySummary> _summaries(String sql, List<Object?> args) => [
        for (final r in _db.select(sql, args))
          EntrySummary(
            id: r['id'] as int,
            type: EntryType.fromDb(r['type'] as String),
            title: r['title'] as String,
            projectName: r['project_name'] as String?,
            customTypeId: r['custom_type_id'] as int?,
          ),
      ];

  List<Project> listProjects() => [
        for (final r in _db.select(
            'SELECT id, name FROM projects ORDER BY name COLLATE NOCASE;'))
          Project(r['id'] as int, r['name'] as String),
      ];

  List<String> listTags() => [
        for (final r in _db.select(
            'SELECT name FROM tags ORDER BY name COLLATE NOCASE;'))
          r['name'] as String,
      ];

  // -------------------------------------------------------------- delete

  /// Deletes an entry. Its logins, commands, tags and links go with it, and
  /// the schema's trigger removes its search row.
  void deleteEntry(int id) => _tx(() {
        _db.execute('DELETE FROM entries WHERE id = ?;', [id]);
        _deleteUnused();
      });

  /// Deletes a project; its entries stay, with no project.
  void deleteProject(String name) => _tx(() {
        final ids = [
          for (final r in _db.select(
              'SELECT e.id FROM entries e JOIN projects p '
              'ON p.id = e.project_id WHERE p.name = ?;',
              [name]))
            r['id'] as int,
        ];
        _db.execute('DELETE FROM projects WHERE name = ?;', [name]);
        ids.forEach(_reindex); // their project name leaves the index
      });

  // -------------------------------------------------------------- search

  /// Full-text search. Every word is wrapped in quotes (with a prefix `*`) so
  /// input like `192.0.2.10` or `a"b` can never be a syntax error.
  List<EntrySummary> search(String text) {
    final terms = text
        .split(RegExp(r'\s+'))
        .where((t) => t.isNotEmpty)
        .map((t) => '"${t.replaceAll('"', '""')}"*')
        .join(' ');
    if (terms.isEmpty) return const [];
    return _summaries(
      'SELECT e.id, e.type, e.title, e.custom_type_id, p.name AS project_name '
      'FROM search_index s JOIN entries e ON e.id = s.rowid '
      'LEFT JOIN projects p ON p.id = e.project_id '
      'WHERE search_index MATCH ? ORDER BY rank;',
      [terms],
    );
  }

  /// Rewrites the search row for [id] from what is currently in the database.
  /// Login secrets are deliberately never read into the index.
  void _reindex(int id) {
    final e = _load(id);
    if (e == null) return;
    // Custom values count, except secret fields.
    final searchable = {
      for (final r in _db.select(
          "SELECT id FROM custom_fields WHERE kind != 'secret';"))
        r['id'] as int,
    };
    final parts = <String?>[
      for (final f in e.fieldValues.entries)
        if (searchable.contains(f.key)) f.value,
      e.body, e.symptom, e.steps, e.host, e.url, e.projectName,
      ...e.tags,
      for (final l in e.logins) ...[l.label, l.username, l.remark],
      for (final c in e.commands) ...[c.label, c.command],
    ];
    final content = parts.where((p) => p != null && p.isNotEmpty).join('\n');
    _db.execute('DELETE FROM search_index WHERE rowid = ?;', [id]);
    _db.execute(
      'INSERT INTO search_index (rowid, title, content) VALUES (?, ?, ?);',
      [id, e.title, content],
    );
  }

  // -------------------------------------------------------- custom types

  List<CustomType> listCustomTypes() => [
        for (final r in _db.select(
            'SELECT id FROM custom_types ORDER BY position, id;'))
          getCustomType(r['id'] as int)!,
      ];

  CustomType? getCustomType(int id) {
    final rows = _db.select('SELECT * FROM custom_types WHERE id = ?;', [id]);
    if (rows.isEmpty) return null;
    final r = rows.first;
    return CustomType(
      id: id,
      name: r['name'] as String,
      icon: r['icon'] as String,
      fields: [
        for (final f in _db.select(
            'SELECT * FROM custom_fields WHERE type_id = ? '
            'ORDER BY position, id;', [id]))
          CustomField(
            id: f['id'] as int,
            label: f['label'] as String,
            kind: FieldKind.fromDb(f['kind'] as String),
          ),
      ],
    );
  }

  /// Creates (id == null) or updates a custom type and its fields.
  /// Fields with an id are updated, fields without one are added, and fields
  /// left out are removed together with their saved values. Afterwards every
  /// entry of the type is re-indexed, so a removed field or a field changed
  /// to "secret" immediately leaves the search index.
  int saveCustomType(CustomType t) => _tx(() {
        final name = t.name.trim();
        if (name.isEmpty) throw CustomTypeException('Give the type a name.');
        for (final f in t.fields) {
          if (f.label.trim().isEmpty) {
            throw CustomTypeException('Every field needs a name.');
          }
        }
        final clash = _db.select(
          'SELECT id FROM custom_types WHERE name = ? AND id IS NOT ?;',
          [name, t.id],
        );
        if (clash.isNotEmpty) {
          throw CustomTypeException('A type called "$name" already exists.');
        }

        int id;
        if (t.id == null) {
          final pos = _db.select(
              'SELECT COALESCE(MAX(position), -1) + 1 AS p FROM custom_types;')
              .first['p'] as int;
          _db.execute(
            'INSERT INTO custom_types (name, icon, position) VALUES (?, ?, ?);',
            [name, t.icon, pos],
          );
          id = _db.lastInsertRowId;
        } else {
          id = t.id!;
          _db.execute(
              'UPDATE custom_types SET name = ?, icon = ? WHERE id = ?;',
              [name, t.icon, id]);
          if (_db.updatedRows == 0) throw StateError('No custom type $id');
          final keep = t.fields.map((f) => f.id).whereType<int>().toList();
          final existing = [
            for (final r in _db.select(
                'SELECT id FROM custom_fields WHERE type_id = ?;', [id]))
              r['id'] as int,
          ];
          if (keep.any((k) => !existing.contains(k))) {
            throw ArgumentError('A field does not belong to this type');
          }
          for (final f in existing.where((f) => !keep.contains(f))) {
            _db.execute('DELETE FROM custom_fields WHERE id = ?;', [f]);
          }
        }

        for (var i = 0; i < t.fields.length; i++) {
          final f = t.fields[i];
          if (f.id == null) {
            _db.execute(
              'INSERT INTO custom_fields (type_id, label, kind, position) '
              'VALUES (?, ?, ?, ?);',
              [id, f.label.trim(), f.kind.dbName, i],
            );
          } else {
            _db.execute(
              'UPDATE custom_fields SET label = ?, kind = ?, position = ? '
              'WHERE id = ?;',
              [f.label.trim(), f.kind.dbName, i, f.id],
            );
          }
        }

        for (final r in _db.select(
            'SELECT id FROM entries WHERE custom_type_id = ?;', [id])) {
          _reindex(r['id'] as int);
        }
        return id;
      });

  int countEntriesOfCustomType(int id) => _db.select(
        'SELECT count(*) AS n FROM entries WHERE custom_type_id = ?;',
        [id],
      ).first['n'] as int;

  /// How many entries have a saved value for this field (used to warn before
  /// a field is removed).
  int countFieldValues(int fieldId) => _db.select(
        'SELECT count(*) AS n FROM entry_field_values WHERE field_id = ?;',
        [fieldId],
      ).first['n'] as int;

  /// Deletes a type with no entries. Refuses otherwise, so entries are never
  /// lost by accident.
  void deleteCustomType(int id) => _tx(() {
        final n = countEntriesOfCustomType(id);
        if (n > 0) {
          throw CustomTypeException(
              'This type is used by $n ${n == 1 ? 'entry' : 'entries'}. '
              'Delete those first.');
        }
        _db.execute('DELETE FROM custom_types WHERE id = ?;', [id]);
      });
}
