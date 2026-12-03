import 'package:material_ui/material_ui.dart';

import '../data/vault_database.dart';
import 'backup_dialog.dart';
import 'vault_session.dart';

const minPasswordLength = 8;

/// Shows "create master password" on first run, otherwise "unlock".
class UnlockScreen extends StatefulWidget {
  const UnlockScreen({super.key, required this.session});
  final VaultSession session;

  @override
  State<UnlockScreen> createState() => _UnlockScreenState();
}

class _UnlockScreenState extends State<UnlockScreen> {
  // A controller holds what the user typed in a text field.
  final _password = TextEditingController();
  final _confirm = TextEditingController();
  bool _obscure = true;
  bool _busy = false;
  String? _error;

  bool get _isCreate => widget.session.state == SessionState.noVault;

  @override
  void dispose() {
    _password.dispose();
    _confirm.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy) return;
    final pw = _password.text;
    if (_isCreate) {
      if (pw.length < minPasswordLength) {
        setState(() => _error =
            'Use at least $minPasswordLength characters for the master password.');
        return;
      }
      if (pw != _confirm.text) {
        setState(() => _error = 'The two passwords do not match.');
        return;
      }
    } else if (pw.isEmpty) {
      return;
    }

    setState(() {
      _busy = true;
      _error = null;
    });
    // Opening is slow on purpose (key derivation) and blocks the UI thread,
    // so give the spinner a moment to appear first.
    await Future<void>.delayed(const Duration(milliseconds: 50));

    String? error;
    try {
      _isCreate ? widget.session.create(pw) : widget.session.unlock(pw);
    } on WrongPasswordException {
      error = 'Wrong password.';
    } catch (_) {
      // Deliberately generic: never put details that might hold the password
      // on screen or in logs.
      error = 'Could not open the vault.';
    }
    // Success or failure, don't keep the typed password around.
    _password.clear();
    _confirm.clear();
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
    final create = _isCreate;
    return Scaffold(
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Icon(Icons.lock_outline, size: 48, color: scheme.primary),
                const SizedBox(height: 12),
                Text(
                  create ? 'Create master password' : 'Unlock Work Vault',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
                const SizedBox(height: 20),
                if (create) ...[
                  Container(
                    key: const Key('no-reset-warning'),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: scheme.errorContainer,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      'There is NO password reset. If you forget this master '
                      'password, your data cannot be recovered by anyone.',
                      style: TextStyle(color: scheme.onErrorContainer),
                    ),
                  ),
                  const SizedBox(height: 16),
                ],
                TextField(
                  key: const Key('password'),
                  controller: _password,
                  autofocus: true,
                  obscureText: _obscure,
                  enableSuggestions: false,
                  autocorrect: false,
                  enabled: !_busy,
                  onSubmitted: (_) => create ? null : _submit(),
                  decoration: InputDecoration(
                    labelText: 'Master password',
                    suffixIcon: IconButton(
                      tooltip: _obscure ? 'Show password' : 'Hide password',
                      icon: Icon(_obscure
                          ? Icons.visibility_outlined
                          : Icons.visibility_off_outlined),
                      onPressed: () => setState(() => _obscure = !_obscure),
                    ),
                  ),
                ),
                if (create) ...[
                  const SizedBox(height: 12),
                  TextField(
                    key: const Key('confirm'),
                    controller: _confirm,
                    obscureText: _obscure,
                    enableSuggestions: false,
                    autocorrect: false,
                    enabled: !_busy,
                    onSubmitted: (_) => _submit(),
                    decoration:
                        const InputDecoration(labelText: 'Type it again'),
                  ),
                ],
                if (_error != null) ...[
                  const SizedBox(height: 12),
                  Text(_error!,
                      key: const Key('error'),
                      style: TextStyle(color: scheme.error)),
                ],
                const SizedBox(height: 20),
                FilledButton(
                  key: const Key('submit'),
                  onPressed: _busy ? null : _submit,
                  child: _busy
                      ? const SizedBox(
                          height: 20,
                          width: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Text(create ? 'Create vault' : 'Unlock'),
                ),
                if (create) ...[
                  const SizedBox(height: 8),
                  TextButton(
                    key: const Key('restore-first-run'),
                    onPressed: _busy
                        ? null
                        : () => showRestoreDialog(context, widget.session),
                    child: const Text('Restore from a backup instead…'),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
