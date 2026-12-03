import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';
import 'package:work_vault/data/models.dart';
import 'package:work_vault/data/schema.dart';
import 'package:work_vault/data/vault_database.dart';
import 'package:work_vault/data/vault_repository.dart';

// Dummy values only (192.0.2.x is a documentation-only IP range).
const _pw = 'dummy-master-pw';
const _loginSecret = 'dummy-login-secret-98765';

void main() {
  late Directory tmp;
  late String path;
  late VaultDatabase vault;
  late VaultRepository repo;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('vault_repo_test_');
    path = p.join(tmp.path, 'test.vault');
    vault = VaultDatabase.create(path, _pw);
    repo = VaultRepository(vault.db);
  });

  tearDown(() {
    try {
      vault.close();
    } catch (_) {}
    tmp.deleteSync(recursive: true);
  });

  Entry server() => Entry(
        type: EntryType.server,
        title: 'Dummy web server',
        projectName: 'Dummy Project',
        host: '192.0.2.10',
        url: 'https://dummy.example/admin',
        body: 'Runs the dummy site',
        tags: ['prod', 'linux'],
        logins: [
          Login(label: 'root', username: 'dummyadmin', secret: _loginSecret,
              remark: 'rotate monthly'),
        ],
      );

  test('a new vault is at the latest version and opens again', () {
    vault.close();
    vault = VaultDatabase.open(path, _pw);
    expect(vault.db.select('PRAGMA user_version;').first.values.first,
        latestSchemaVersion);
  });

  group('round trip', () {
    test('server', () {
      final id = repo.saveEntry(server());
      final e = repo.getEntry(id)!;
      expect(e.type, EntryType.server);
      expect(e.title, 'Dummy web server');
      expect(e.projectName, 'Dummy Project');
      expect(e.host, '192.0.2.10');
      expect(e.url, 'https://dummy.example/admin');
      expect(e.tags, ['linux', 'prod']);
      expect(e.logins.single.username, 'dummyadmin');
      expect(e.logins.single.secret, _loginSecret);
      expect(e.logins.single.remark, 'rotate monthly');
      expect(e.createdAt, isNotNull);
    });

    test('service', () {
      final id = repo.saveEntry(Entry(
        type: EntryType.service,
        title: 'Dummy service',
        url: 'https://service.example',
        logins: [
          Login(label: 'a', secret: 's1'),
          Login(label: 'b', secret: 's2'),
        ],
      ));
      final e = repo.getEntry(id)!;
      expect(e.type, EntryType.service);
      expect(e.logins.map((l) => l.label), ['a', 'b']);
    });

    test('error fix with ordered commands and a linked server', () {
      final serverId = repo.saveEntry(server());
      final id = repo.saveEntry(Entry(
        type: EntryType.errorFix,
        title: 'Dummy 502 error',
        symptom: 'Gateway error',
        steps: 'Restart the thing',
        commands: [
          CommandItem(label: 'first', command: 'dummy-cmd one'),
          CommandItem(command: 'dummy-cmd two'),
        ],
        linkedEntryIds: [serverId],
      ));
      final e = repo.getEntry(id)!;
      expect(e.symptom, 'Gateway error');
      expect(e.steps, 'Restart the thing');
      expect(e.commands.map((c) => c.command), ['dummy-cmd one', 'dummy-cmd two']);
      expect(e.linkedEntryIds, [serverId]);
    });

    test('command, link and note', () {
      final c = repo.saveEntry(Entry(
        type: EntryType.command,
        title: 'List files',
        body: 'Shows files',
        commands: [CommandItem(command: 'ls -la')],
      ));
      final l = repo.saveEntry(Entry(
          type: EntryType.link, title: 'Docs', url: 'https://docs.example',
          body: 'Docs home'));
      final n = repo.saveEntry(
          Entry(type: EntryType.note, title: 'Idea', body: 'Some text'));
      expect(repo.getEntry(c)!.commands.single.command, 'ls -la');
      expect(repo.getEntry(l)!.url, 'https://docs.example');
      expect(repo.getEntry(n)!.body, 'Some text');
      expect(repo.getEntry(n)!.projectName, isNull);
    });

    test('missing entry gives null', () => expect(repo.getEntry(999), isNull));
  });

  group('edit, delete and lists', () {
    test('editing replaces logins, commands and tags', () {
      final id = repo.saveEntry(server());
      repo.saveEntry(Entry(
        id: id,
        type: EntryType.server,
        title: 'Renamed',
        tags: ['only'],
        logins: [Login(label: 'new')],
      ));
      final e = repo.getEntry(id)!;
      expect(e.title, 'Renamed');
      expect(e.tags, ['only']);
      expect(e.logins.single.label, 'new');
      expect(e.host, isNull);
      expect(repo.listEntries().length, 1);
    });

    test('editing a missing entry fails', () {
      expect(() => repo.saveEntry(Entry(id: 42, type: EntryType.note, title: 'x')),
          throwsStateError);
    });

    test('delete removes children and the search row', () {
      final id = repo.saveEntry(server());
      repo.deleteEntry(id);
      expect(repo.getEntry(id), isNull);
      for (final t in ['logins', 'entry_tags', 'search_index']) {
        expect(vault.db.select('SELECT count(*) AS n FROM $t;').first['n'], 0,
            reason: t);
      }
    });

    test('deleting a linked-to entry removes the link only', () {
      final s = repo.saveEntry(server());
      final f = repo.saveEntry(Entry(
          type: EntryType.errorFix, title: 'Fix', linkedEntryIds: [s]));
      repo.deleteEntry(s);
      expect(repo.getEntry(f)!.linkedEntryIds, isEmpty);
    });

    test('deleting a project keeps its entries, without a project', () {
      final id = repo.saveEntry(server());
      repo.deleteProject('Dummy Project');
      expect(repo.getEntry(id)!.projectName, isNull);
      expect(repo.search('Dummy Project'), isEmpty); // gone from index too
      expect(repo.search('192.0.2.10').single.id, id);
    });

    test('filters and lists', () {
      repo.saveEntry(server());
      repo.saveEntry(Entry(type: EntryType.note, title: 'alpha note'));
      expect(repo.listEntries().length, 2);
      expect(repo.listEntries(type: EntryType.server).single.title,
          'Dummy web server');
      expect(repo.listEntries(projectName: 'Dummy Project').length, 1);
      expect(repo.listProjects().map((x) => x.name), ['Dummy Project']);
      expect(repo.listTags(), ['linux', 'prod']);
    });

    test('projects and tags nobody uses any more are removed', () {
      final a = repo.saveEntry(server()); // Dummy Project, tags prod+linux
      final b = repo.saveEntry(Entry(
          type: EntryType.note, title: 'n', projectName: 'Dummy Project',
          tags: ['prod']));
      // Move entry a elsewhere: project and 'prod' are still used by b.
      repo.saveEntry(Entry(
          id: a, type: EntryType.server, title: 's', projectName: 'Other'));
      expect(repo.listProjects().map((x) => x.name),
          ['Dummy Project', 'Other']);
      expect(repo.listTags(), ['prod']); // 'linux' went with entry a's edit
      repo.deleteEntry(b);
      expect(repo.listProjects().map((x) => x.name), ['Other']);
      expect(repo.listTags(), isEmpty);
      repo.deleteEntry(a);
      expect(repo.listProjects(), isEmpty);
    });

    test('tags are case-insensitive and de-duplicated', () {
      final id = repo.saveEntry(Entry(
          type: EntryType.note, title: 't', tags: ['Prod', 'prod', ' ']));
      expect(repo.getEntry(id)!.tags, ['Prod']);
    });
  });

  group('integrity', () {
    test('foreign keys are enforced: link to a missing entry fails', () {
      expect(
        () => repo.saveEntry(Entry(
            type: EntryType.errorFix, title: 'x', linkedEntryIds: [777])),
        throwsA(isA<SqliteException>()),
      );
    });

    test('a failed save leaves nothing behind (transaction)', () {
      expect(
        () => repo.saveEntry(Entry(
          type: EntryType.server,
          title: 'half saved',
          tags: ['t'],
          logins: [Login(label: 'l')],
          linkedEntryIds: [777],
        )),
        throwsA(isA<SqliteException>()),
      );
      for (final t in ['entries', 'logins', 'tags', 'entry_tags', 'search_index']) {
        expect(vault.db.select('SELECT count(*) AS n FROM $t;').first['n'], 0,
            reason: t);
      }
    });

    test('an entry cannot link to itself', () {
      final id = repo.saveEntry(server());
      expect(
          () => repo.saveEntry(Entry(
              id: id, type: EntryType.server, title: 'x', linkedEntryIds: [id])),
          throwsArgumentError);
    });
  });

  group('search', () {
    setUp(() {
      repo.saveEntry(server());
      repo.saveEntry(Entry(
        type: EntryType.command,
        title: 'Restart',
        commands: [CommandItem(command: 'systemctl restart dummysvc')],
      ));
    });

    test('finds by title, host, tag, username, remark, project and command', () {
      for (final q in ['web', '192.0.2.10', 'linux', 'dummyadmin', 'rotate',
        'Dummy Project', 'dummysvc', 'ROOT']) {
        expect(repo.search(q), isNotEmpty, reason: q);
      }
      expect(repo.search('systemctl').single.title, 'Restart');
    });

    test('prefix matching works while typing', () {
      expect(repo.search('dummya').single.title, 'Dummy web server');
    });

    test('odd input is never a syntax error', () {
      for (final q in ['192.0.2.10', 'a"b', '"', '(', 'x AND', 'NEAR(', '*', ' ',
        "it's", '-']) {
        expect(() => repo.search(q), returnsNormally, reason: q);
      }
      expect(repo.search(''), isEmpty);
    });

    test('passwords are never searchable', () {
      expect(repo.search(_loginSecret), isEmpty);
      expect(repo.search('dummy-login-secret-98765'), isEmpty);
      expect(repo.search('98765'), isEmpty);
      final content = vault.db
          .select('SELECT content FROM search_index;')
          .map((r) => r['content'])
          .join();
      expect(content.contains('98765'), isFalse);
    });

    test('edits update the index', () {
      final id = repo.search('192.0.2.10').single.id;
      repo.saveEntry(Entry(
          id: id, type: EntryType.server, title: 'Moved', host: '192.0.2.99'));
      expect(repo.search('192.0.2.10'), isEmpty);
      expect(repo.search('192.0.2.99').single.id, id);
    });
  });

  test('file on disk holds no plaintext dummy values', () {
    repo.saveEntry(server());
    vault.close();
    final text = latin1.decode(File(path).readAsBytesSync());
    expect(text.startsWith('SQLite format 3'), isFalse);
    for (final v in ['192.0.2.10', 'dummyadmin', _loginSecret, 'Dummy web server']) {
      expect(text.contains(v), isFalse, reason: v);
    }
  });

  group('custom types', () {
    const wifiSecret = 'dummy-wifi-secret-5551';

    CustomType wifi() => const CustomType(name: 'Wi-Fi', icon: 'wifi', fields: [
          CustomField(label: 'SSID', kind: FieldKind.text),
          CustomField(label: 'Password', kind: FieldKind.secret),
          CustomField(label: 'Portal', kind: FieldKind.url),
        ]);

    /// Saves the Wi-Fi type and one entry of it. Returns (type, entry id).
    (CustomType, int) withEntry() {
      final typeId = repo.saveCustomType(wifi());
      final t = repo.getCustomType(typeId)!;
      final f = t.fields;
      final id = repo.saveEntry(Entry(
        type: EntryType.custom,
        customTypeId: typeId,
        title: 'Office wifi',
        tags: ['demo'],
        fieldValues: {
          f[0].id!: 'DummyNet-Guest',
          f[1].id!: wifiSecret,
          f[2].id!: 'https://portal.example.test/login',
        },
      ));
      return (t, id);
    }

    test('type and fields round trip, in order', () {
      final id = repo.saveCustomType(wifi());
      final t = repo.getCustomType(id)!;
      expect(t.name, 'Wi-Fi');
      expect(t.icon, 'wifi');
      expect(t.fields.map((f) => f.label), ['SSID', 'Password', 'Portal']);
      expect(t.fields.map((f) => f.kind),
          [FieldKind.text, FieldKind.secret, FieldKind.url]);
      expect(repo.listCustomTypes().single.id, id);
    });

    test('entry round trip keeps values and type', () {
      final (t, id) = withEntry();
      final e = repo.getEntry(id)!;
      expect(e.type, EntryType.custom);
      expect(e.customTypeId, t.id);
      expect(e.fieldValues[t.fields[0].id], 'DummyNet-Guest');
      expect(e.fieldValues[t.fields[1].id], wifiSecret);
      expect(repo.listEntries(customTypeId: t.id).single.id, id);
      expect(repo.listEntries(customTypeId: t.id).single.customTypeId, t.id);
      expect(repo.listEntries(type: EntryType.note), isEmpty);
    });

    test('plain values are searchable, secret values are not', () {
      final (_, id) = withEntry();
      expect(repo.search('DummyNet-Guest').single.id, id);
      expect(repo.search('portal.example.test').single.id, id);
      expect(repo.search(wifiSecret), isEmpty);
      expect(repo.search('5551'), isEmpty);
      final content = vault.db
          .select('SELECT content FROM search_index;')
          .map((r) => r['content'])
          .join();
      expect(content.contains('5551'), isFalse);
    });

    test('changing a field to secret removes its values from the index', () {
      final (t, id) = withEntry();
      expect(repo.search('DummyNet-Guest').single.id, id);
      repo.saveCustomType(CustomType(
        id: t.id,
        name: t.name,
        icon: t.icon,
        fields: [
          CustomField(id: t.fields[0].id, label: 'SSID', kind: FieldKind.secret),
          t.fields[1],
          t.fields[2],
        ],
      ));
      expect(repo.search('DummyNet-Guest'), isEmpty);
    });

    test('rename, reorder, add and remove fields', () {
      final (t, id) = withEntry();
      repo.saveCustomType(CustomType(
        id: t.id,
        name: 'Wireless',
        icon: 'wifi',
        fields: [
          t.fields[2], // reordered first
          CustomField(id: t.fields[0].id, label: 'Network', kind: FieldKind.text),
          const CustomField(label: 'Notes', kind: FieldKind.multiline),
          // Password (fields[1]) removed
        ],
      ));
      final after = repo.getCustomType(t.id!)!;
      expect(after.name, 'Wireless');
      expect(after.fields.map((f) => f.label), ['Portal', 'Network', 'Notes']);
      final e = repo.getEntry(id)!;
      expect(e.fieldValues.containsKey(t.fields[1].id), isFalse,
          reason: 'values of a removed field go with it');
      expect(e.fieldValues[t.fields[0].id], 'DummyNet-Guest');
      expect(repo.search('Network'), isEmpty); // labels are not indexed
      expect(repo.search('DummyNet-Guest').single.id, id);
    });

    test('names must be non-empty and unique; fields need names', () {
      repo.saveCustomType(wifi());
      expect(() => repo.saveCustomType(const CustomType(name: '  ')),
          throwsA(isA<CustomTypeException>()));
      expect(() => repo.saveCustomType(const CustomType(name: 'wi-fi')),
          throwsA(isA<CustomTypeException>()));
      expect(
          () => repo.saveCustomType(const CustomType(name: 'Other', fields: [
                CustomField(label: ' ', kind: FieldKind.text),
              ])),
          throwsA(isA<CustomTypeException>()));
      expect(repo.listCustomTypes().length, 1);
    });

    test('a type in use cannot be deleted; an unused one can', () {
      final (t, id) = withEntry();
      expect(() => repo.deleteCustomType(t.id!),
          throwsA(isA<CustomTypeException>()));
      expect(repo.getCustomType(t.id!), isNotNull);
      repo.deleteEntry(id);
      repo.deleteCustomType(t.id!);
      expect(repo.listCustomTypes(), isEmpty);
    });

    test('values for a field of another type are refused', () {
      final (t, _) = withEntry();
      final other = repo.saveCustomType(const CustomType(
          name: 'Other', fields: [CustomField(label: 'X', kind: FieldKind.text)]));
      expect(
        () => repo.saveEntry(Entry(
          type: EntryType.custom,
          customTypeId: other,
          title: 'bad',
          fieldValues: {t.fields[0].id!: 'v'},
        )),
        throwsArgumentError,
      );
      // Nothing half-saved.
      expect(repo.listEntries(customTypeId: other), isEmpty);
    });

    test('a custom entry without a type is refused', () {
      expect(() => repo.saveEntry(Entry(type: EntryType.custom, title: 'x')),
          throwsArgumentError);
    });

    test('file on disk holds no plaintext custom values', () {
      withEntry();
      vault.close();
      final text = latin1.decode(File(path).readAsBytesSync());
      for (final v in [wifiSecret, 'DummyNet-Guest', 'Office wifi', 'Wi-Fi']) {
        expect(text.contains(v), isFalse, reason: v);
      }
    });
  });
}
