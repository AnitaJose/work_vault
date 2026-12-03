import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:work_vault/app/browser_controller.dart';
import 'package:work_vault/app/demo_data.dart';
import 'package:work_vault/data/models.dart';
import 'package:work_vault/data/vault_database.dart';
import 'package:work_vault/data/vault_repository.dart';

void main() {
  late Directory tmp;
  late VaultDatabase vault;
  late VaultRepository repo;
  late BrowserController c;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('vault_ctrl_test_');
    vault = VaultDatabase.create(p.join(tmp.path, 'c.vault'), 'dummy-master-pw');
    repo = VaultRepository(vault.db);
    seedDemoData(repo);
    c = BrowserController(repo);
  });

  tearDown(() {
    c.dispose();
    vault.close();
    tmp.deleteSync(recursive: true);
  });

  test('demo data seeds once and only into an empty vault', () {
    final n = repo.listEntries().length;
    expect(n, 10);
    seedDemoData(repo);
    expect(repo.listEntries().length, n);
  });

  test('starts on All', () {
    expect(c.isAll, isTrue);
    expect(c.results.length, 10);
    expect(c.projects.map((x) => x.name), ['Demo Project A', 'Demo Project B']);
  });

  test('filter by type and by project', () {
    c.showType(EntryType.server);
    expect(c.results.map((r) => r.type).toSet(), {EntryType.server});
    expect(c.results.length, 2);
    c.showProject('Demo Project A');
    expect(c.type, isNull);
    expect(c.results.every((r) => r.projectName == 'Demo Project A'), isTrue);
    c.showAll();
    expect(c.results.length, 10);
  });

  test('search replaces the filter and clearing it returns to All', () {
    c.showType(EntryType.note);
    c.setQuery('192.0.2.10');
    expect(c.type, isNull);
    expect(c.isSearching, isTrue);
    expect(c.results.map((r) => r.title),
        containsAll(['Demo web server', 'Demo meeting notes']));
    c.setQuery('  ');
    expect(c.isAll, isTrue);
    expect(c.results.length, 10);
  });

  test('search never finds a password', () {
    c.setQuery('demo-fake-password-1');
    expect(c.results, isEmpty);
  });

  test('select loads the full entry, openEntry jumps and clears filters', () {
    c.showType(EntryType.note);
    c.select(c.results.first.id);
    expect(c.selected, isNotNull);
    final server = repo.listEntries(type: EntryType.server).first.id;
    c.openEntry(server);
    expect(c.isAll, isTrue);
    expect(c.selected!.id, server);
    expect(c.selected!.logins, isNotEmpty);
  });

  test('refresh drops a deleted selection', () {
    final id = c.results.first.id;
    c.select(id);
    repo.deleteEntry(id);
    c.refresh();
    expect(c.selected, isNull);
    expect(c.results.length, 9);
  });

  test('save selects the entry and leaves a filter that would hide it', () {
    c.showType(EntryType.server);
    final id = c.save(Entry(type: EntryType.note, title: 'Fresh note'));
    expect(c.isAll, isTrue);
    expect(c.selected!.id, id);
    expect(c.results.any((r) => r.id == id), isTrue);
  });

  test('save keeps a filter that still shows the entry', () {
    c.showType(EntryType.note);
    c.save(Entry(type: EntryType.note, title: 'Another note'));
    expect(c.type, EntryType.note);
  });

  test('deleting the last entry of the viewed project resets the filter', () {
    final id = c.save(Entry(
        type: EntryType.note, title: 'Solo', projectName: 'Solo Project'));
    c.showProject('Solo Project');
    expect(c.results.single.id, id);
    c.deleteEntry(id);
    expect(c.project, isNull);
    expect(c.selected, isNull);
    expect(c.projects.map((x) => x.name), isNot(contains('Solo Project')));
  });
}
