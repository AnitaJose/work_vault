import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:work_vault/app/app.dart';
import 'package:work_vault/app/clipboard_guard.dart';
import 'package:work_vault/app/vault_session.dart';
import 'package:work_vault/data/backup.dart';
import 'package:work_vault/data/models.dart';
import 'package:work_vault/data/vault_database.dart';
import 'package:work_vault/data/vault_repository.dart';

// Dummy values only.
const _pw = 'dummy-master-pw';
const _otherPw = 'dummy-backup-pw';

void main() {
  late Directory tmp;
  late VaultSession session;
  String? clip; // the fake system clipboard

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('vault_sec_test_');
    session = VaultSession(p.join(tmp.path, 'vault', 's.vault'))..create(_pw);
    clip = null;
  });

  tearDown(() {
    session.dispose();
    tmp.deleteSync(recursive: true);
  });

  void fakeClipboard(WidgetTester t) {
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
  }

  Future<void> start(WidgetTester t, {bool demo = false}) async {
    t.view.physicalSize = const Size(1400, 900);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    fakeClipboard(t);
    await t.pumpWidget(WorkVaultApp(session: session, seedDemo: demo));
    await t.pump();
  }

  Future<void> tapKey(WidgetTester t, String key) async {
    await t.tap(find.byKey(Key(key)));
    await t.pump(const Duration(milliseconds: 400));
  }

  Future<void> enter(WidgetTester t, String key, String text) async {
    await t.enterText(find.byKey(Key(key)), text);
    await t.pump();
  }

  group('ClipboardGuard', () {
    testWidgets('clears the secret after 30 s', (t) async {
      fakeClipboard(t);
      final g = ClipboardGuard();
      await g.copySecret('dummy-secret');
      expect(clip, 'dummy-secret');
      await t.pump(const Duration(seconds: 29));
      expect(clip, 'dummy-secret');
      await t.pump(const Duration(seconds: 2));
      await t.pump();
      expect(clip, '');
      g.dispose();
    });

    testWidgets('leaves alone something you copied yourself', (t) async {
      fakeClipboard(t);
      final g = ClipboardGuard();
      await g.copySecret('dummy-secret');
      clip = 'something the user copied'; // changed elsewhere
      await t.pump(const Duration(seconds: 31));
      await t.pump();
      expect(clip, 'something the user copied');
      g.dispose();
    });

    testWidgets('a newer copy restarts the timer', (t) async {
      fakeClipboard(t);
      final g = ClipboardGuard();
      await g.copySecret('first');
      await t.pump(const Duration(seconds: 20));
      await g.copySecret('second');
      await t.pump(const Duration(seconds: 20)); // 40 s after the first
      expect(clip, 'second');
      await t.pump(const Duration(seconds: 11));
      await t.pump();
      expect(clip, '');
      g.dispose();
    });

    testWidgets('clearNow clears at once', (t) async {
      fakeClipboard(t);
      final g = ClipboardGuard();
      await g.copySecret('dummy-secret');
      await g.clearNow();
      expect(clip, '');
      expect(g.hasPending, isFalse);
      g.dispose();
    });
  });

  group('copy password in the UI', () {
    testWidgets('copies, says it will clear, then clears after 30 s',
        (t) async {
      await start(t, demo: true);
      await t.tap(find.text('Demo web server'));
      await t.pump();
      await t.tap(find.byTooltip('Copy password').first);
      await t.pump();
      expect(clip, 'demo-fake-password-1');
      expect(find.textContaining('clears in 30 s'), findsOneWidget);
      await t.pump(const Duration(seconds: 31));
      await t.pump();
      expect(clip, '');
    });

    testWidgets('copying a username has no timer', (t) async {
      await start(t, demo: true);
      await t.tap(find.text('Demo web server'));
      await t.pump();
      await t.tap(find.byTooltip('Copy User').first);
      await t.pump();
      expect(clip, 'demo-root');
      await t.pump(const Duration(seconds: 40));
      expect(clip, 'demo-root');
    });

    testWidgets('locking clears a copied password at once', (t) async {
      await start(t, demo: true);
      await t.tap(find.text('Demo web server'));
      await t.pump();
      await t.tap(find.byTooltip('Copy password').first);
      await t.pump();
      expect(clip, 'demo-fake-password-1');
      await tapKey(t, 'lock');
      await t.pump();
      expect(clip, '');
    });
  });

  group('auto-lock', () {
    testWidgets('locks after 5 idle minutes and closes the database',
        (t) async {
      await start(t);
      await t.pump(const Duration(minutes: 4, seconds: 59));
      expect(session.state, SessionState.unlocked);
      await t.pump(const Duration(seconds: 2));
      expect(session.state, SessionState.locked);
      expect(session.vault, isNull);
      expect(find.text('Unlock Work Vault'), findsOneWidget);
    });

    testWidgets('keyboard and mouse activity restart the countdown',
        (t) async {
      await start(t);
      await t.pump(const Duration(minutes: 4, seconds: 59));
      await t.sendKeyEvent(LogicalKeyboardKey.shiftLeft);
      await t.pump(const Duration(minutes: 4, seconds: 59));
      expect(session.state, SessionState.unlocked);
      await t.tapAt(const Offset(1000, 500));
      await t.pump(const Duration(minutes: 4, seconds: 59));
      expect(session.state, SessionState.unlocked);
      await t.pump(const Duration(seconds: 2));
      expect(session.state, SessionState.locked);
    });

    testWidgets('an open dialog is closed when it locks', (t) async {
      await start(t);
      await tapKey(t, 'backup');
      expect(find.text('Back up now'), findsOneWidget);
      await t.pump(const Duration(minutes: 5, seconds: 1));
      await t.pump(const Duration(milliseconds: 400));
      expect(find.text('Back up now'), findsNothing);
      expect(find.text('Unlock Work Vault'), findsOneWidget);
    });

    testWidgets('no countdown while locked; unlocking starts a new one',
        (t) async {
      session.lock();
      await start(t);
      await t.pump(const Duration(minutes: 10));
      expect(session.state, SessionState.locked);
      session.unlock(_pw);
      await t.pump();
      await t.pump(const Duration(minutes: 5, seconds: 1));
      expect(session.state, SessionState.locked);
    });
  });

  group('backup dialog', () {
    testWidgets('backs up into the chosen folder', (t) async {
      await start(t, demo: true);
      final dir = p.join(tmp.path, 'chosen');
      await tapKey(t, 'backup');
      await enter(t, 'backup-dir', dir);
      await tapKey(t, 'backup-now');
      final shown = t.widget<SelectableText>(find.byKey(const Key('backup-result'))).data!;
      expect(shown, contains(dir));
      final files = listBackups(dir);
      expect(files.length, 1);
      // It opens with the same password and holds the demo entries.
      final b = VaultDatabase.open(files.single, _pw);
      expect(VaultRepository(b.db).listEntries().length, 10);
      b.close();
    });

    testWidgets('default folder is "backups" next to the vault', (t) async {
      await start(t);
      await tapKey(t, 'backup');
      final field = t.widget<TextField>(find.byKey(const Key('backup-dir')));
      expect(field.controller!.text, p.join(tmp.path, 'vault', 'backups'));
    });

    testWidgets('a bad folder shows an error and the app carries on',
        (t) async {
      await start(t);
      final notAFolder = p.join(tmp.path, 'file.txt')..let((f) => File(f).writeAsStringSync('x'));
      await tapKey(t, 'backup');
      await enter(t, 'backup-dir', notAFolder);
      await tapKey(t, 'backup-now');
      expect(find.text('The backup failed.'), findsOneWidget);
      expect(session.state, SessionState.unlocked);
    });
  });

  group('restore dialog', () {
    late String other;

    setUp(() {
      other = p.join(tmp.path, 'other.vault');
      final o = VaultDatabase.create(other, _otherPw);
      VaultRepository(o.db)
          .saveEntry(Entry(type: EntryType.note, title: 'From backup'));
      o.close();
    });

    Future<void> openRestore(WidgetTester t) async {
      await tapKey(t, 'backup');
      await tapKey(t, 'restore');
    }

    Future<void> submit(WidgetTester t, String path, String pw) async {
      await enter(t, 'restore-path', path);
      await enter(t, 'restore-password', pw);
      await t.tap(find.byKey(const Key('restore-confirm')));
      await t.pump();
      await t.pump(const Duration(milliseconds: 100));
      await t.pump(const Duration(milliseconds: 400));
    }

    testWidgets('wrong password: error shown, nothing changes', (t) async {
      await start(t, demo: true);
      await openRestore(t);
      await submit(t, other, 'dummy-wrong-pw');
      expect(find.byKey(const Key('restore-error')), findsOneWidget);
      expect(find.textContaining('Wrong password'), findsOneWidget);
      expect(session.state, SessionState.unlocked);
      expect(File('${session.path}.before-restore').existsSync(), isFalse);
      // The password box was cleared.
      expect(
          t.widget<TextField>(find.byKey(const Key('restore-password'))).controller!.text,
          isEmpty);
    });

    testWidgets('missing file shows its message', (t) async {
      await start(t);
      await openRestore(t);
      await submit(t, p.join(tmp.path, 'nope.vault'), _otherPw);
      expect(find.text('No file at that path.'), findsOneWidget);
    });

    testWidgets('success: locks, dialogs close, backup password unlocks it',
        (t) async {
      await start(t, demo: true);
      await openRestore(t);
      await submit(t, other, _otherPw);
      expect(session.state, SessionState.locked);
      expect(session.vault, isNull);
      expect(find.text('Unlock Work Vault'), findsOneWidget);
      expect(find.text('Restore from backup'), findsNothing); // dialog closed
      expect(File('${session.path}.before-restore').existsSync(), isTrue);

      // The old password no longer works; the backup's does.
      await enter(t, 'password', _pw);
      await t.tap(find.byKey(const Key('submit')));
      await t.pump();
      await t.pump(const Duration(milliseconds: 100));
      expect(find.text('Wrong password.'), findsOneWidget);
      await enter(t, 'password', _otherPw);
      await t.tap(find.byKey(const Key('submit')));
      await t.pump();
      await t.pump(const Duration(milliseconds: 100));
      await t.pump();
      expect(find.text('From backup'), findsWidgets);
    });

    testWidgets('lists backups found in the default folder', (t) async {
      await start(t);
      await tapKey(t, 'backup');
      await tapKey(t, 'backup-now');
      final name = p.basename(listBackups(p.join(tmp.path, 'vault', 'backups')).single);
      await tapKey(t, 'restore');
      await tapKey(t, 'found-$name');
      expect(
          t.widget<TextField>(find.byKey(const Key('restore-path'))).controller!.text,
          endsWith(name));
    });

    testWidgets('first-run screen can restore too', (t) async {
      session.dispose();
      final fresh = VaultSession(p.join(tmp.path, 'fresh', 'f.vault'));
      session = fresh;
      await start(t);
      expect(find.text('Create master password'), findsOneWidget);
      await tapKey(t, 'restore-first-run');
      await submit(t, other, _otherPw);
      expect(fresh.state, SessionState.locked);
      expect(find.text('Unlock Work Vault'), findsOneWidget);
    });
  });
}

extension _Let<T> on T {
  void let(void Function(T) f) => f(this);
}
