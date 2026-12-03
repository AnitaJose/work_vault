import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:work_vault/app/app.dart';
import 'package:work_vault/app/vault_session.dart';
import 'package:work_vault/data/models.dart';
import 'package:work_vault/data/vault_repository.dart';

// Dummy values only.
void main() {
  late Directory tmp;
  late VaultSession session;
  late VaultRepository repo;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('vault_typeed_test_');
    session = VaultSession(p.join(tmp.path, 't.vault'))..create('dummy-master-pw');
    repo = VaultRepository(session.vault!.db);
  });

  tearDown(() {
    session.dispose();
    tmp.deleteSync(recursive: true);
  });

  Future<void> start(WidgetTester t) async {
    t.view.physicalSize = const Size(1400, 900);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(WorkVaultApp(session: session, openUrl: (_) async => true));
    await t.pump();
  }

  Future<void> tapKey(WidgetTester t, String key) async {
    await t.tap(find.byKey(Key(key)));
    await t.pump();
  }

  Future<void> pickKind(WidgetTester t, int field, String label) async {
    await tapKey(t, 'type-field-$field-kind');
    await t.tap(find.text(label).last);
    await t.pump();
  }

  /// Saves a Wi-Fi type with one entry that has values. Returns the type id.
  int seedWifi() {
    final id = repo.saveCustomType(const CustomType(
      name: 'Wi-Fi',
      icon: 'wifi',
      fields: [
        CustomField(label: 'SSID', kind: FieldKind.text),
        CustomField(label: 'Password', kind: FieldKind.secret),
      ],
    ));
    final f = repo.getCustomType(id)!.fields;
    repo.saveEntry(Entry(
      type: EntryType.custom,
      customTypeId: id,
      title: 'Demo office wifi',
      fieldValues: {f[0].id!: 'DummyNet', f[1].id!: 'dummy-wifi-secret'},
    ));
    return id;
  }

  testWidgets('create a type with fields, icon and kinds', (t) async {
    await start(t);
    await tapKey(t, 'new-type');
    expect(find.text('New type'), findsWidgets);

    await t.enterText(find.byKey(const Key('type-name')), 'Licences');
    await tapKey(t, 'type-icon-key');
    await tapKey(t, 'add-field');
    await t.enterText(find.byKey(const Key('type-field-0-label')), 'Product');
    await tapKey(t, 'add-field');
    await t.enterText(find.byKey(const Key('type-field-1-label')), 'Serial');
    await pickKind(t, 1, 'Secret');
    await tapKey(t, 'save-type');

    final saved = repo.listCustomTypes().single;
    expect(saved.name, 'Licences');
    expect(saved.icon, 'key');
    expect(saved.fields.map((f) => f.label), ['Product', 'Serial']);
    expect(saved.fields.map((f) => f.kind), [FieldKind.text, FieldKind.secret]);

    // Dialog closed; the type is in the sidebar and selected.
    expect(find.byKey(const Key('type-name')), findsNothing);
    expect(find.byKey(Key('custom-type-${saved.id}')), findsOneWidget);
    expect(find.byIcon(Icons.key), findsWidgets);
  });

  testWidgets('a missing name or duplicate name shows a message', (t) async {
    seedWifi();
    await start(t);
    await tapKey(t, 'new-type');
    await tapKey(t, 'save-type');
    expect(find.text('Give the type a name.'), findsOneWidget);

    await t.enterText(find.byKey(const Key('type-name')), 'wi-fi');
    await tapKey(t, 'save-type');
    expect(find.text('A type called "wi-fi" already exists.'), findsOneWidget);
    expect(find.byKey(const Key('type-name')), findsOneWidget); // still open
    expect(repo.listCustomTypes().length, 1);

    await t.enterText(find.byKey(const Key('type-name')), 'Other');
    await tapKey(t, 'add-field'); // a field with no name
    await tapKey(t, 'save-type');
    expect(find.text('Every field needs a name.'), findsOneWidget);
  });

  testWidgets('cancel saves nothing', (t) async {
    await start(t);
    await tapKey(t, 'new-type');
    await t.enterText(find.byKey(const Key('type-name')), 'Nope');
    await tapKey(t, 'cancel-type');
    expect(find.byKey(const Key('type-name')), findsNothing);
    expect(repo.listCustomTypes(), isEmpty);
  });

  testWidgets('edit: rename, reorder fields, keep their values', (t) async {
    final id = seedWifi();
    await start(t);
    await tapKey(t, 'edit-type-$id');
    expect(find.text('Edit type'), findsOneWidget);
    expect(find.byKey(const Key('delete-type')), findsOneWidget);

    await t.enterText(find.byKey(const Key('type-name')), 'Wireless');
    await tapKey(t, 'type-field-0-down');
    await tapKey(t, 'save-type');

    final after = repo.getCustomType(id)!;
    expect(after.name, 'Wireless');
    expect(after.fields.map((f) => f.label), ['Password', 'SSID']);
    final e = repo.getEntry(repo.listEntries().single.id)!;
    expect(e.fieldValues.length, 2); // nothing lost by reordering
  });

  testWidgets('removing a field with saved values asks first', (t) async {
    final id = seedWifi();
    await start(t);
    await tapKey(t, 'edit-type-$id');
    await tapKey(t, 'type-field-1-remove'); // Password
    await tapKey(t, 'save-type');

    expect(find.text('Remove Password?'), findsOneWidget);
    expect(find.textContaining('Saved values in 1 entry'), findsOneWidget);

    await tapKey(t, 'confirm-no');
    expect(repo.getCustomType(id)!.fields.length, 2); // nothing happened

    await tapKey(t, 'save-type');
    await tapKey(t, 'confirm-yes');
    expect(repo.getCustomType(id)!.fields.map((f) => f.label), ['SSID']);
    expect(repo.getEntry(repo.listEntries().single.id)!.fieldValues.length, 1);
  });

  testWidgets('removing an unused field needs no confirmation', (t) async {
    final id = repo.saveCustomType(const CustomType(
        name: 'Empty', fields: [CustomField(label: 'A', kind: FieldKind.text)]));
    await start(t);
    await tapKey(t, 'edit-type-$id');
    await tapKey(t, 'type-field-0-remove');
    await tapKey(t, 'save-type');
    expect(find.byKey(const Key('confirm-yes')), findsNothing);
    expect(repo.getCustomType(id)!.fields, isEmpty);
  });

  testWidgets('delete: an unused type goes, a used one is refused', (t) async {
    final used = seedWifi();
    final unused = repo.saveCustomType(const CustomType(name: 'Spare'));
    await start(t);

    await tapKey(t, 'edit-type-$unused');
    await tapKey(t, 'delete-type');
    await tapKey(t, 'confirm-yes');
    expect(repo.getCustomType(unused), isNull);
    expect(find.byKey(Key('custom-type-$unused')), findsNothing);

    await tapKey(t, 'edit-type-$used');
    await tapKey(t, 'delete-type');
    await tapKey(t, 'confirm-yes');
    expect(find.textContaining('used by 1 entry'), findsOneWidget);
    expect(repo.getCustomType(used), isNotNull);
  });
}
