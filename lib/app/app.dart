import 'package:material_ui/material_ui.dart';

import 'home_screen.dart';
import 'theme.dart';
import 'unlock_screen.dart';
import 'vault_session.dart';

class WorkVaultApp extends StatelessWidget {
  const WorkVaultApp({super.key, required this.session, this.seedDemo = false});
  final VaultSession session;

  /// Fill an empty vault with fake demo entries (debug builds only).
  final bool seedDemo;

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
            ? HomeScreen(session: session, seedDemo: seedDemo)
            : UnlockScreen(
                key: ValueKey(session.state),
                session: session,
              ),
      ),
    );
  }
}
