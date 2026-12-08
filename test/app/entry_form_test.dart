import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:work_vault/app/app.dart';
import 'package:work_vault/app/vault_session.dart';
import 'package:work_vault/data/models.dart';
import 'package:work_vault/data/vault_repository.dart';

// Dummy values only.
const _secret = 'dummy-form-secret-777';

void main() {
  late Directory tmp;
  late VaultSession session;
  late VaultRepository repo;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('vault_form_test_');
    session = VaultSession(p.join(tmp.path, 'f.vault'))..create('dummy-master-pw');
    repo = VaultRepository(session.vault!.db);
  });

  tearDown(() {
    session.dispose();
    tmp.deleteSync(recursive: true);
  });

  Future<void> start(WidgetTester t, {bool demo = false}) async {
    t.view.physicalSize = const Size(1400, 2200); // tall: no scrolling needed
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(WorkVaultApp(session: session, seedDemo: demo));
    await t.pump();
  }

  Future<void> fill(WidgetTester t, String key, String text) async {
    final f = find.byKey(Key(key));
    await t.ensureVisible(f);
    await t.enterText(f, text);
    await t.pump();
  }

  Future<void> tapKey(WidgetTester t, String key) async {
    final f = find.byKey(Key(key));
    await t.ensureVisible(f);
    await t.tap(f);
    await t.pump(const Duration(milliseconds: 400));
  }

  Future<void> tapText(WidgetTester t, String text) async {
    await t.tap(find.text(text).first);
    await t.pump(const Duration(milliseconds: 400));
  }

  Entry saved(String title) =>
      repo.getEntry(repo.listEntries().firstWhere((e) => e.title == title).id)!;

  group('create each type', () {
    testWidgets('server with login, project and tags', (t) async {
      await start(t);
      await tapKey(t, 'new');
      expect(find.text('New entry'), findsOneWidget);
      await fill(t, 'title', 'Form server');
      await fill(t, 'host', '192.0.2.77');
      await fill(t, 'url', 'https://form.demo.example');
      await tapKey(t, 'add-login');
      await fill(t, 'login-0-label', 'root');
      await fill(t, 'login-0-username', 'demo-user');
      await fill(t, 'login-0-secret', _secret);
      await fill(t, 'login-0-remark', 'demo remark');
      await fill(t, 'body', 'some notes');
      await fill(t, 'project', 'Form Project');
      await fill(t, 'tags', 'alpha, beta, ');
      await tapKey(t, 'save');

      final e = saved('Form server');
      expect(e.type, EntryType.server);
      expect(e.host, '192.0.2.77');
      expect(e.url, 'https://form.demo.example');
      expect(e.body, 'some notes');
      expect(e.projectName, 'Form Project');
      expect(e.tags, ['alpha', 'beta']);
      expect(e.logins.single.username, 'demo-user');
      expect(e.logins.single.secret, _secret);
      expect(e.logins.single.remark, 'demo remark');

      // Shown in the detail pane, password still masked.
      expect(find.byKey(const Key('edit')), findsOneWidget);
      expect(find.text(_secret), findsNothing);
      // Searchable by host, but never by password.
      expect(repo.search('192.0.2.77').single.id, e.id);
      expect(repo.search(_secret), isEmpty);
      expect(repo.search('777'), isEmpty);
    });

    testWidgets('service', (t) async {
      await start(t);
      await tapKey(t, 'new');
      await tapKey(t, 'type-service');
      expect(find.byKey(const Key('host')), findsNothing);
      await fill(t, 'title', 'Form service');
      await fill(t, 'url', 'https://svc.demo.example');
      await tapKey(t, 'save');
      final e = saved('Form service');
      expect(e.type, EntryType.service);
      expect(e.url, 'https://svc.demo.example');
      expect(e.host, isNull);
    });

    testWidgets('error fix with commands and a linked server', (t) async {
      await start(t, demo: true);
      await tapKey(t, 'new');
      await tapKey(t, 'type-error_fix');
      await fill(t, 'title', 'Form fix');
      await fill(t, 'symptom', 'it breaks');
      await fill(t, 'steps', 'fix it');
      await tapKey(t, 'add-command');
      await fill(t, 'command-0-label', 'first');
      await fill(t, 'command-0-text', 'demo-cmd --one');
      await tapKey(t, 'add-command');
      await fill(t, 'command-1-text', 'demo-cmd --two');
      await tapKey(t, 'linked');
      await t.tap(find.text('Demo database server').last);
      await t.pump(const Duration(milliseconds: 400));
      await tapKey(t, 'save');
      final e = saved('Form fix');
      expect(e.symptom, 'it breaks');
      expect(e.commands.map((c) => c.command), ['demo-cmd --one', 'demo-cmd --two']);
      expect(e.commands.first.label, 'first');
      expect(repo.getEntry(e.linkedEntryIds.single)!.title, 'Demo database server');
    });

    testWidgets('command, link and note', (t) async {
      await start(t);
      await tapKey(t, 'new');
      await tapKey(t, 'type-command');
      await fill(t, 'title', 'Form command');
      await fill(t, 'command-0-text', 'echo demo');
      await fill(t, 'body', 'prints demo');
      expect(find.byKey(const Key('add-command')), findsNothing); // exactly one
      await tapKey(t, 'save');
      expect(saved('Form command').commands.single.command, 'echo demo');
      expect(saved('Form command').body, 'prints demo');

      await tapKey(t, 'new');
      await tapKey(t, 'type-link');
      await fill(t, 'title', 'Form link');
      await fill(t, 'url', 'https://link.demo.example');
      await fill(t, 'body', 'a description');
      await tapKey(t, 'save');
      expect(saved('Form link').url, 'https://link.demo.example');

      await tapKey(t, 'new');
      await tapKey(t, 'type-note');
      await fill(t, 'title', 'Form note');
      await fill(t, 'body', 'note text');
      await tapKey(t, 'save');
      expect(saved('Form note').body, 'note text');
      expect(saved('Form note').projectName, isNull);
    });
  });

  group('validation', () {
    testWidgets('empty title is rejected and nothing is saved', (t) async {
      await start(t);
      await tapKey(t, 'new');
      await tapKey(t, 'save');
      expect(find.text('Required'), findsOneWidget);
      expect(find.byKey(const Key('save-error')), findsOneWidget);
      expect(repo.listEntries(), isEmpty);
    });

    testWidgets('link needs a URL, login needs a label, command needs text',
        (t) async {
      await start(t);
      await tapKey(t, 'new');
      await tapKey(t, 'type-link');
      await fill(t, 'title', 'x');
      await tapKey(t, 'save');
      expect(find.text('Required'), findsOneWidget); // the URL

      await tapKey(t, 'type-server');
      await tapKey(t, 'add-login');
      await tapKey(t, 'save');
      expect(find.text('Required'), findsOneWidget); // the login label

      await tapKey(t, 'type-error_fix');
      await tapKey(t, 'add-command');
      await tapKey(t, 'save');
      expect(find.text('Required'), findsOneWidget); // the command text
      expect(repo.listEntries(), isEmpty);
    });
  });

  group('secrets in the form', () {
    testWidgets('password is hidden until shown', (t) async {
      await start(t);
      await tapKey(t, 'new');
      await tapKey(t, 'add-login');
      await fill(t, 'login-0-secret', _secret);
      bool obscured() => t
          .widget<EditableText>(find.descendant(
              of: find.byKey(const Key('login-0-secret')),
              matching: find.byType(EditableText)))
          .obscureText;
      expect(obscured(), isTrue);
      await tapKey(t, 'login-0-show');
      expect(obscured(), isFalse);
    });

    testWidgets('a key keeps its line breaks', (t) async {
      await start(t);
      await tapKey(t, 'new');
      await fill(t, 'title', 'Key holder');
      await tapKey(t, 'add-login');
      await fill(t, 'login-0-label', 'deploy key');
      await tapKey(t, 'login-0-iskey');
      await fill(t, 'login-0-secret', 'dummy-key-line-1\ndummy-key-line-2');
      await tapKey(t, 'save');
      expect(saved('Key holder').logins.single.secret,
          'dummy-key-line-1\ndummy-key-line-2');

      // Editing it again: the key starts hidden behind a mask.
      await tapKey(t, 'edit');
      expect(find.byKey(const Key('login-0-secret-hidden')), findsOneWidget);
      expect(find.textContaining('dummy-key-line'), findsNothing);
    });
  });

  group('edit', () {
    testWidgets('changes fields and logins, keeps untouched passwords',
        (t) async {
      await start(t, demo: true);
      await tapText(t, 'Demo web server');
      await tapKey(t, 'edit');
      expect(find.text('Edit server'), findsOneWidget);
      expect(find.byKey(const Key('type-note')), findsNothing); // type fixed
      await fill(t, 'title', 'Renamed server');
      await tapKey(t, 'remove-login-1');
      await tapKey(t, 'save');

      final e = saved('Renamed server');
      expect(e.logins.length, 1);
      expect(e.logins.single.secret, 'demo-fake-password-1');
      expect(e.tags, ['demo', 'linux']);
      expect(e.host, '192.0.2.10');
      expect(find.text('Renamed server'), findsWidgets); // list + detail
      expect(repo.search('Renamed').length, 1);
      expect(repo.search('demo-deploy'), isEmpty); // removed login left the index
    });
  });

  group('delete', () {
    testWidgets('asks first; cancel keeps, confirm deletes', (t) async {
      await start(t, demo: true);
      await tapText(t, 'Demo disk usage');
      await tapKey(t, 'delete');
      expect(find.text('Delete "Demo disk usage"?'), findsOneWidget);
      await tapKey(t, 'cancel-delete');
      expect(find.text('Demo disk usage'), findsWidgets);

      await tapKey(t, 'delete');
      await tapKey(t, 'confirm-delete');
      expect(find.text('Demo disk usage'), findsNothing);
      expect(find.text('Select an entry'), findsOneWidget);
      expect(repo.listEntries().any((e) => e.title == 'Demo disk usage'), isFalse);
    });
  });

  group('unsaved changes', () {
    testWidgets('clicking another entry asks before discarding', (t) async {
      await start(t, demo: true);
      await tapKey(t, 'new');
      await fill(t, 'title', 'half typed');
      await tapText(t, 'Demo wiki');
      expect(find.text('Discard changes?'), findsOneWidget);
      await tapKey(t, 'keep-editing');
      expect(find.text('New entry'), findsOneWidget);

      await tapText(t, 'Demo wiki');
      await tapKey(t, 'discard');
      expect(find.byKey(const Key('open-url')), findsOneWidget); // wiki shown
      expect(repo.listEntries().any((e) => e.title == 'half typed'), isFalse);
    });

    testWidgets('cancel: no prompt when clean, prompt when edited', (t) async {
      await start(t);
      await tapKey(t, 'new');
      await tapKey(t, 'cancel');
      expect(find.text('Discard changes?'), findsNothing);
      expect(find.text('Select an entry'), findsOneWidget);

      await tapKey(t, 'new');
      await fill(t, 'title', 'typed');
      await tapKey(t, 'cancel');
      expect(find.text('Discard changes?'), findsOneWidget);
      await tapKey(t, 'discard');
      expect(find.text('Select an entry'), findsOneWidget);
    });
  });

  testWidgets('Ctrl+S saves', (t) async {
    await start(t);
    await tapKey(t, 'new');
    await fill(t, 'title', 'Saved by shortcut');
    await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await t.sendKeyEvent(LogicalKeyboardKey.keyS);
    await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await t.pump(const Duration(milliseconds: 400));
    expect(repo.listEntries().single.title, 'Saved by shortcut');
  });

  testWidgets('Cmd+S saves on macOS', (t) async {
    await start(t);
    await tapKey(t, 'new');
    await fill(t, 'title', 'Saved by Cmd+S');
    await t.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
    await t.sendKeyEvent(LogicalKeyboardKey.keyS);
    await t.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
    await t.pump(const Duration(milliseconds: 400));
    expect(repo.listEntries().single.title, 'Saved by Cmd+S');
  }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

  testWidgets('new entry starts with the current filter, suggestions fill project',
      (t) async {
    await start(t, demo: true);
    await tapText(t, 'Links');
    await tapKey(t, 'new');
    // Started from the Links filter, so the form starts as a Link.
    expect(t.widget<ChoiceChip>(find.byKey(const Key('type-link'))).selected,
        isTrue);
    expect(t.widget<ChoiceChip>(find.byKey(const Key('type-server'))).selected,
        isFalse);

    await tapKey(t, 'suggest-Demo Project B');
    expect(
        t.widget<TextFormField>(find.byKey(const Key('project'))).controller!.text,
        'Demo Project B');
    await tapKey(t, 'suggest-database');
    await tapKey(t, 'suggest-demo');
    expect(
        t.widget<TextFormField>(find.byKey(const Key('tags'))).controller!.text,
        'database, demo');
  });
}
