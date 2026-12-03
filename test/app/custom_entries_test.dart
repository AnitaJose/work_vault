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
const _secret = 'dummy-custom-secret-4242';

void main() {
  late Directory tmp;
  late VaultSession session;
  late VaultRepository repo;
  late int typeId;
  late List<CustomField> fields; // SSID, Password, Portal, Notes
  String? clip;
  final opened = <Uri>[];

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('vault_custom_test_');
    session = VaultSession(p.join(tmp.path, 'c.vault'))..create('dummy-master-pw');
    repo = VaultRepository(session.vault!.db);
    typeId = repo.saveCustomType(const CustomType(
      name: 'Wi-Fi',
      icon: 'wifi',
      fields: [
        CustomField(label: 'SSID', kind: FieldKind.text),
        CustomField(label: 'Password', kind: FieldKind.secret),
        CustomField(label: 'Portal', kind: FieldKind.url),
        CustomField(label: 'Location', kind: FieldKind.multiline),
      ],
    ));
    fields = repo.getCustomType(typeId)!.fields;
    clip = null;
    opened.clear();
  });

  tearDown(() {
    session.dispose();
    tmp.deleteSync(recursive: true);
  });

  Future<void> start(WidgetTester t) async {
    t.view.physicalSize = const Size(1400, 2200);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          clip = (call.arguments as Map)['text'] as String?;
        } else if (call.method == 'Clipboard.getData') {
          return clip == null ? null : {'text': clip};
        }
        return null;
      },
    );
    await t.pumpWidget(WorkVaultApp(
      session: session,
      openUrl: (uri) async {
        opened.add(uri);
        return true;
      },
    ));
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

  int seedEntry() => repo.saveEntry(Entry(
        type: EntryType.custom,
        customTypeId: typeId,
        title: 'Demo office wifi',
        fieldValues: {
          fields[0].id!: 'DummyNet',
          fields[1].id!: _secret,
          fields[2].id!: 'https://portal.example.test/login',
          fields[3].id!: 'Floor 2\nmeeting room',
        },
      ));

  testWidgets('new entry from the custom type filter starts as that type',
      (t) async {
    await start(t);
    await tapKey(t, 'custom-type-$typeId');
    await tapKey(t, 'new');
    final chip = t.widget<ChoiceChip>(find.byKey(Key('type-custom-$typeId')));
    expect(chip.selected, isTrue);
    for (final f in fields) {
      expect(find.byKey(Key('custom-${f.id}')), findsOneWidget, reason: f.label);
    }
    // Built-in fields are not shown.
    expect(find.byKey(const Key('host')), findsNothing);
    expect(find.byKey(const Key('add-login')), findsNothing);
  });

  testWidgets('create a custom entry and see it in the detail pane', (t) async {
    await start(t);
    await tapKey(t, 'new');
    await tapKey(t, 'type-custom-$typeId');
    await fill(t, 'title', 'Demo office wifi');
    await fill(t, 'custom-${fields[0].id}', ' DummyNet ');
    await fill(t, 'custom-${fields[1].id}', _secret);
    await fill(t, 'custom-${fields[2].id}', 'https://portal.example.test/login');
    await fill(t, 'custom-${fields[3].id}', 'Floor 2');
    await fill(t, 'tags', 'demo');
    await tapKey(t, 'save');

    final e = repo.getEntry(repo.listEntries().single.id)!;
    expect(e.type, EntryType.custom);
    expect(e.customTypeId, typeId);
    expect(e.fieldValues[fields[0].id], 'DummyNet'); // trimmed
    expect(e.fieldValues[fields[1].id], _secret);
    expect(e.tags, ['demo']);

    // Shown after saving: plain values visible, secret masked.
    expect(find.text('Wi-Fi'), findsWidgets);
    expect(find.text('DummyNet'), findsOneWidget);
    expect(find.text('https://portal.example.test/login'), findsOneWidget);
    expect(find.text('Floor 2'), findsOneWidget);
    expect(find.text(_secret), findsNothing);
    expect(find.text('••••••••'), findsOneWidget);
  });

  testWidgets('empty custom values are not stored', (t) async {
    await start(t);
    await tapKey(t, 'new');
    await tapKey(t, 'type-custom-$typeId');
    await fill(t, 'title', 'Just a title');
    await fill(t, 'custom-${fields[0].id}', '   ');
    await tapKey(t, 'save');
    expect(repo.getEntry(repo.listEntries().single.id)!.fieldValues, isEmpty);
  });

  testWidgets('the secret box is hidden until the eye is pressed', (t) async {
    await start(t);
    await tapKey(t, 'new');
    await tapKey(t, 'type-custom-$typeId');
    EditableText box() => t.widget<EditableText>(find.descendant(
        of: find.byKey(Key('custom-${fields[1].id}')),
        matching: find.byType(EditableText)));
    expect(box().obscureText, isTrue);
    await tapKey(t, 'custom-${fields[1].id}-show');
    expect(box().obscureText, isFalse);
    await tapKey(t, 'custom-${fields[1].id}-show');
    expect(box().obscureText, isTrue);
  });

  testWidgets('edit keeps untouched values and changes the edited ones',
      (t) async {
    final id = seedEntry();
    await start(t);
    await t.tap(find.text('Demo office wifi'));
    await t.pump();
    await tapKey(t, 'edit');
    expect(find.byKey(Key('type-custom-$typeId')), findsNothing); // type fixed
    expect(find.text('Edit wi-fi'), findsOneWidget);

    await fill(t, 'custom-${fields[0].id}', 'DummyNet-2');
    await tapKey(t, 'save');

    final e = repo.getEntry(id)!;
    expect(e.fieldValues[fields[0].id], 'DummyNet-2');
    expect(e.fieldValues[fields[1].id], _secret);
    expect(e.fieldValues[fields[3].id], 'Floor 2\nmeeting room');
  });

  group('detail pane', () {
    testWidgets('secret is masked, can be shown, and URL opens', (t) async {
      seedEntry();
      await start(t);
      await t.tap(find.text('Demo office wifi'));
      await t.pump();
      expect(find.text(_secret), findsNothing);
      await tapKey(t, 'reveal-field-${fields[1].id}');
      expect(find.text(_secret), findsOneWidget);
      await tapKey(t, 'reveal-field-${fields[1].id}');
      expect(find.text(_secret), findsNothing);

      await tapKey(t, 'open-url-${fields[2].id}');
      expect(opened.single.toString(), 'https://portal.example.test/login');
    });

    testWidgets('only http(s) URLs open', (t) async {
      final id = seedEntry();
      repo.saveEntry(Entry(
        id: id,
        type: EntryType.custom,
        customTypeId: typeId,
        title: 'Demo office wifi',
        fieldValues: {fields[2].id!: 'javascript:alert(1)'},
      ));
      await start(t);
      await t.tap(find.text('Demo office wifi'));
      await t.pump();
      await tapKey(t, 'open-url-${fields[2].id}');
      expect(opened, isEmpty);
      expect(find.text('Only http and https links can be opened.'),
          findsOneWidget);
    });

    testWidgets('copying the secret clears the clipboard after 30 s',
        (t) async {
      seedEntry();
      await start(t);
      await t.tap(find.text('Demo office wifi'));
      await t.pump();
      await tapKey(t, 'copy-secret-field-${fields[1].id}');
      expect(clip, _secret);
      expect(find.textContaining('clears in 30 s'), findsOneWidget);
      await t.pump(const Duration(seconds: 31));
      await t.pump();
      expect(clip, '');
    });

    testWidgets('copying a plain value sets no timer', (t) async {
      seedEntry();
      await start(t);
      await t.tap(find.text('Demo office wifi'));
      await t.pump();
      await t.tap(find.byTooltip('Copy SSID'));
      await t.pump();
      expect(clip, 'DummyNet');
      await t.pump(const Duration(seconds: 40));
      expect(clip, 'DummyNet');
    });

    testWidgets('locking clears a copied custom secret at once', (t) async {
      seedEntry();
      await start(t);
      await t.tap(find.text('Demo office wifi'));
      await t.pump();
      await tapKey(t, 'copy-secret-field-${fields[1].id}');
      expect(clip, _secret);
      await tapKey(t, 'lock');
      await t.pump();
      expect(clip, '');
    });
  });

  testWidgets('search finds plain values but never the secret', (t) async {
    seedEntry();
    await start(t);
    await t.enterText(find.byKey(const Key('search')), 'DummyNet');
    await t.pump(const Duration(milliseconds: 300));
    await t.pump();
    expect(find.text('Demo office wifi'), findsOneWidget);

    await t.enterText(find.byKey(const Key('search')), '4242');
    await t.pump(const Duration(milliseconds: 300));
    await t.pump();
    expect(find.text('Demo office wifi'), findsNothing);
    expect(find.textContaining('No results'), findsOneWidget);
  });
}
