// Back up now / Restore from backup dialogs.
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../data/backup.dart';
import '../data/vault_database.dart';
import '../data/schema.dart';
import 'theme.dart';
import 'vault_session.dart';

/// Backups go here unless you type another folder.
String defaultBackupDir(VaultSession s) => p.join(p.dirname(s.path), 'backups');

Future<void> showBackupDialog(BuildContext context, VaultSession session) =>
    showDialog<void>(
      context: context,
      builder: (_) => _BackupDialog(session: session),
    );

Future<void> showRestoreDialog(BuildContext context, VaultSession session) =>
    showDialog<void>(
      context: context,
      builder: (_) => _RestoreDialog(session: session),
    );

class _BackupDialog extends StatefulWidget {
  const _BackupDialog({required this.session});
  final VaultSession session;

  @override
  State<_BackupDialog> createState() => _BackupDialogState();
}

class _BackupDialogState extends State<_BackupDialog> {
  late final _dir = TextEditingController(text: defaultBackupDir(widget.session));
  String? _result;
  bool _ok = false;

  @override
  void dispose() {
    _dir.dispose();
    super.dispose();
  }

  void _run() {
    try {
      final path = widget.session.backup(_dir.text.trim());
      setState(() {
        _ok = true;
        _result = 'Backup saved to:\n$path';
      });
    } on BackupException catch (e) {
      setState(() {
        _ok = false;
        _result = e.message;
      });
    } catch (_) {
      setState(() {
        _ok = false;
        _result = 'The backup failed.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return AlertDialog(
      title: const Text('Back up'),
      content: SizedBox(
        width: 460,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('A backup is a copy of your encrypted vault. It still '
                'needs your master password to open.'),
            const SizedBox(height: 16),
            TextField(
              key: const Key('backup-dir'),
              controller: _dir,
              style: const TextStyle(fontFamily: monoFont),
              decoration: const InputDecoration(labelText: 'Save into folder'),
            ),
            if (_result != null) ...[
              const SizedBox(height: 16),
              SelectableText(_result!,
                  key: const Key('backup-result'),
                  style: TextStyle(color: _ok ? null : scheme.error)),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          key: const Key('restore'),
          onPressed: () async {
            await showRestoreDialog(context, widget.session);
          },
          child: const Text('Restore from backup…'),
        ),
        TextButton(
          key: const Key('backup-close'),
          onPressed: () => Navigator.pop(context),
          child: const Text('Close'),
        ),
        FilledButton(
          key: const Key('backup-now'),
          onPressed: _run,
          child: const Text('Back up now'),
        ),
      ],
    );
  }
}

class _RestoreDialog extends StatefulWidget {
  const _RestoreDialog({required this.session});
  final VaultSession session;

  @override
  State<_RestoreDialog> createState() => _RestoreDialogState();
}

class _RestoreDialogState extends State<_RestoreDialog> {
  final _path = TextEditingController();
  final _password = TextEditingController();
  late final List<String> _found = listBackups(defaultBackupDir(widget.session));
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _path.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _restore() async {
    if (_path.text.trim().isEmpty || _password.text.isEmpty) {
      setState(() => _error = 'Enter the backup file and its password.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    await Future<void>.delayed(const Duration(milliseconds: 50));
    String? error;
    try {
      // On success the session locks, which also closes this dialog.
      widget.session.restore(_path.text.trim(), _password.text);
    } on WrongPasswordException {
      error = 'Wrong password for that backup (or it is not a vault file).';
    } on UnsupportedVersionException {
      error = 'That backup was made by a newer version of this app.';
    } on BackupException catch (e) {
      error = e.message;
    } catch (_) {
      error = 'The restore failed. Your current vault was not changed.';
    }
    _password.clear();
    if (mounted) {
      setState(() {
        _busy = false;
        _error = error;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return AlertDialog(
      title: const Text('Restore from backup'),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: scheme.errorContainer,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  'This replaces everything in the vault with the backup. '
                  'Your current vault is kept next to it as '
                  '"${p.basename(widget.session.path)}.before-restore".',
                  style: TextStyle(color: scheme.onErrorContainer),
                ),
              ),
              const SizedBox(height: 16),
              if (_found.isNotEmpty) ...[
                const Text('Backups found:'),
                const SizedBox(height: 4),
                Wrap(spacing: 6, runSpacing: 4, children: [
                  for (final f in _found.take(8))
                    ActionChip(
                      key: Key('found-${p.basename(f)}'),
                      label: Text(p.basename(f)),
                      visualDensity: VisualDensity.compact,
                      onPressed: () => setState(() => _path.text = f),
                    ),
                ]),
                const SizedBox(height: 12),
              ],
              TextField(
                key: const Key('restore-path'),
                controller: _path,
                enabled: !_busy,
                style: const TextStyle(fontFamily: monoFont),
                decoration: const InputDecoration(labelText: 'Backup file'),
              ),
              const SizedBox(height: 12),
              TextField(
                key: const Key('restore-password'),
                controller: _password,
                enabled: !_busy,
                obscureText: true,
                enableSuggestions: false,
                autocorrect: false,
                onSubmitted: (_) => _restore(),
                decoration: const InputDecoration(
                    labelText: "The backup's master password"),
              ),
              if (_error != null) ...[
                const SizedBox(height: 12),
                Text(_error!,
                    key: const Key('restore-error'),
                    style: TextStyle(color: scheme.error)),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          key: const Key('restore-cancel'),
          onPressed: _busy ? null : () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const Key('restore-confirm'),
          onPressed: _busy ? null : _restore,
          child: const Text('Restore'),
        ),
      ],
    );
  }
}
