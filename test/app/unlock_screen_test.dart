import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:work_vault/app/app.dart';
import 'package:work_vault/app/vault_session.dart';

const _pw = 'dummy-master-pw';

void main() {
  late Directory tmp;
  late String path;
  late VaultSession session;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('vault_ui_test_');
    path = p.join(tmp.path, 'sub', 'ui.vault'); // folder does not exist yet
    session = VaultSession(path);
  });

  tearDown(() {
    session.dispose();
    tmp.deleteSync(recursive: true);
  });

  Future<void> start(WidgetTester t) async {
    t.view.physicalSize = const Size(1400, 900);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(WorkVaultApp(session: session));
  }

  Future<void> type(WidgetTester t, String key, String text) async {
    await t.enterText(find.byKey(Key(key)), text);
  }

  Future<void> submit(WidgetTester t) async {
    await t.tap(find.byKey(const Key('submit')));
    await t.pump(); // spinner shows
    await t.pump(const Duration(milliseconds: 100)); // open/create runs
    await t.pump();
  }

  String? error(WidgetTester t) =>
      t.widgetList<Text>(find.byKey(const Key('error'))).firstOrNull?.data;

  String? fieldText(WidgetTester t, String key) =>
      t.widget<TextField>(find.byKey(Key(key))).controller!.text;

  testWidgets('first run shows the warning and two fields', (t) async {
    await start(t);
    expect(find.text('Create master password'), findsOneWidget);
    expect(find.byKey(const Key('no-reset-warning')), findsOneWidget);
    expect(find.byKey(const Key('confirm')), findsOneWidget);
  });

  testWidgets('too short and mismatching passwords are rejected', (t) async {
    await start(t);
    await type(t, 'password', 'short');
    await type(t, 'confirm', 'short');
    await submit(t);
    expect(error(t), contains('at least 8'));

    await type(t, 'password', _pw);
    await type(t, 'confirm', 'dummy-other-pw');
    await submit(t);
    expect(error(t), contains('do not match'));
    expect(File(path).existsSync(), isFalse); // nothing was created
    expect(session.state, SessionState.noVault);
  });

  testWidgets('create, lock, wrong password, then unlock', (t) async {
    await start(t);
    await type(t, 'password', _pw);
    await type(t, 'confirm', _pw);
    await submit(t);
    expect(find.byKey(const Key('search')), findsOneWidget);
    expect(File(path).existsSync(), isTrue);

    await t.tap(find.byKey(const Key('lock')));
    await t.pump();
    expect(session.vault, isNull); // database closed
    expect(find.text('Unlock Work Vault'), findsOneWidget);
    expect(find.byKey(const Key('confirm')), findsNothing);

    await type(t, 'password', 'dummy-wrong-pw');
    await submit(t);
    expect(error(t), 'Wrong password.');
    expect(fieldText(t, 'password'), isEmpty); // cleared after the attempt
    expect(find.byKey(const Key('search')), findsNothing);

    await type(t, 'password', _pw);
    await submit(t);
    expect(find.byKey(const Key('search')), findsOneWidget);
    expect(session.vault, isNotNull);
  });

  testWidgets('an existing vault starts on the unlock screen', (t) async {
    session.create(_pw);
    session.dispose();
    session = VaultSession(path);
    await start(t);
    expect(find.text('Unlock Work Vault'), findsOneWidget);
  });

  testWidgets('show/hide toggles the password field', (t) async {
    await start(t);
    bool obscured() => t
        .widget<EditableText>(find
            .descendant(
                of: find.byKey(const Key('password')),
                matching: find.byType(EditableText)))
        .obscureText;
    expect(obscured(), isTrue);
    await t.tap(find.byTooltip('Show password'));
    await t.pump();
    expect(obscured(), isFalse);
  });
}
