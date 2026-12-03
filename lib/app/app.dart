import 'package:material_ui/material_ui.dart';

import '../data/vault_repository.dart';
import 'theme.dart';
import 'unlock_screen.dart';
import 'vault_session.dart';

class WorkVaultApp extends StatelessWidget {
  const WorkVaultApp({super.key, required this.session});
  final VaultSession session;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Work Vault',
      theme: buildTheme(),
      debugShowCheckedModeBanner: false,
      // Rebuilds whenever the session changes (locked / unlocked).
      home: ListenableBuilder(
        listenable: session,
        builder: (context, _) => session.state == SessionState.unlocked
            ? HomePlaceholder(session: session)
            : UnlockScreen(
                key: ValueKey(session.state),
                session: session,
              ),
      ),
    );
  }
}

/// Stand-in until Milestone 4 adds the three panes.
class HomePlaceholder extends StatelessWidget {
  const HomePlaceholder({super.key, required this.session});
  final VaultSession session;

  @override
  Widget build(BuildContext context) {
    final count = VaultRepository(session.vault!.db).listEntries().length;
    return Scaffold(
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('Vault unlocked'),
            Text('$count entries (the real screens arrive in Milestone 4)'),
            const SizedBox(height: 16),
            FilledButton.icon(
              key: const Key('lock'),
              onPressed: session.lock,
              icon: const Icon(Icons.lock),
              label: const Text('Lock'),
            ),
          ],
        ),
      ),
    );
  }
}
