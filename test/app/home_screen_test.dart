import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:work_vault/app/app.dart';
import 'package:work_vault/app/vault_session.dart';

void main() {
  late Directory tmp;
  late VaultSession session;
  final copied = <String>[];

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('vault_home_test_');
    session = VaultSession(p.join(tmp.path, 'h.vault'))..create('dummy-master-pw');
    copied.clear();
  });

  tearDown(() {
    session.dispose();
    tmp.deleteSync(recursive: true);
  });

  Future<void> start(WidgetTester t) async {
    t.view.physicalSize = const Size(1400, 900);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied.add((call.arguments as Map)['text'] as String);
        }
        return null;
      },
    );
    await t.pumpWidget(WorkVaultApp(session: session, seedDemo: true));
    await t.pump();
  }

  Future<void> search(WidgetTester t, String text) async {
    await t.enterText(find.byKey(const Key('search')), text);
    await t.pump(const Duration(milliseconds: 300)); // past the debounce
    await t.pump();
  }

  testWidgets('shows sidebar, list and an empty detail pane', (t) async {
    await start(t);
    for (final s in ['All', 'Servers', 'Services', 'Error fixes', 'Commands',
      'Links', 'Notes', 'Demo Project A', 'Back up', 'Lock']) {
      expect(find.text(s), findsWidgets, reason: s);
    }
    expect(find.text('Demo web server'), findsOneWidget);
    expect(find.text('Select an entry'), findsOneWidget);
  });

  testWidgets('sidebar filters the list', (t) async {
    await start(t);
    await t.tap(find.text('Links'));
    await t.pump();
    expect(find.text('Demo wiki'), findsOneWidget);
    expect(find.text('Demo web server'), findsNothing);
    await t.tap(find.text('Demo Project A'));
    await t.pump();
    expect(find.text('Demo web server'), findsOneWidget);
    expect(find.text('Demo wiki'), findsNothing);
  });

  testWidgets('search narrows the list; IP address is fine; no results message',
      (t) async {
    await start(t);
    await search(t, '192.0.2.10');
    expect(find.text('Demo web server'), findsOneWidget);
    expect(find.text('Demo meeting notes'), findsOneWidget);
    expect(find.text('Demo wiki'), findsNothing);

    await search(t, 'zzzz"nothing');
    expect(find.text('No results for "zzzz"nothing"'), findsOneWidget);

    await search(t, '');
    expect(find.text('Demo wiki'), findsOneWidget);
  });

  testWidgets('selecting a server shows details; password masked until revealed',
      (t) async {
    await start(t);
    await t.tap(find.text('Demo web server'));
    await t.pump();
    expect(find.text('192.0.2.10'), findsWidgets);
    expect(find.text('demo-root'), findsOneWidget);
    expect(find.text('demo-fake-password-1'), findsNothing);
    expect(find.text('••••••••'), findsNWidgets(2));

    final reveal = find.byTooltip('Show password').first;
    await t.tap(reveal);
    await t.pump();
    expect(find.text('demo-fake-password-1'), findsOneWidget);
    await t.tap(find.byTooltip('Hide password'));
    await t.pump();
    expect(find.text('demo-fake-password-1'), findsNothing);
  });

  testWidgets('copy buttons copy commands and hosts; no password copy',
      (t) async {
    await start(t);
    await t.tap(find.text('Demo 502 Bad Gateway'));
    await t.pump();
    await t.tap(find.byTooltip('Copy command').first);
    await t.pump();
    expect(copied, ['systemctl status demo-app']);
    expect(find.text('Copied'), findsOneWidget);

    await t.tap(find.text('Demo web server').first);
    await t.pump();
    await t.tap(find.byTooltip('Copy Host'));
    await t.pump();
    expect(copied.last, '192.0.2.10');
    expect(find.byTooltip('Copy Password'), findsNothing);
    await t.pump(const Duration(seconds: 2));
  });

  testWidgets('linked server chip jumps to the server', (t) async {
    await start(t);
    await t.tap(find.text('Demo 502 Bad Gateway'));
    await t.pump();
    await t.tap(find.byWidgetPredicate(
        (w) => w.key.toString().startsWith("[<'link-")));
    await t.pump();
    expect(find.text('192.0.2.10'), findsWidgets);
    expect(find.text('Logins'), findsOneWidget);
  });

  testWidgets('Open on a link is a stub that says so', (t) async {
    await start(t);
    await t.tap(find.text('Demo wiki'));
    await t.pump();
    await t.tap(find.byKey(const Key('open-url')));
    await t.pump();
    expect(find.textContaining('not available yet'), findsOneWidget);
    await t.pump(const Duration(seconds: 5));
  });

  testWidgets('Ctrl+K focuses search, Ctrl+N shows the milestone note',
      (t) async {
    await start(t);
    await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await t.sendKeyEvent(LogicalKeyboardKey.keyK);
    await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await t.pump();
    final field = t.widget<TextField>(find.byKey(const Key('search')));
    expect(field.focusNode!.hasFocus, isTrue);

    await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await t.sendKeyEvent(LogicalKeyboardKey.keyN);
    await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await t.pump();
    expect(find.textContaining('Milestone 5'), findsOneWidget);
    await t.pump(const Duration(seconds: 5));
  });

  testWidgets('Lock returns to the unlock screen and closes the database',
      (t) async {
    await start(t);
    await t.tap(find.byKey(const Key('lock')));
    await t.pump();
    expect(session.vault, isNull);
    expect(find.text('Unlock Work Vault'), findsOneWidget);
  });
}
