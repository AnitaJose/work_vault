import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'app/app.dart';
import 'app/vault_session.dart';

/// Where the vault file lives. Set WORK_VAULT_PATH to use another file
/// (handy for trying the app with a throwaway vault).
Future<String> resolveVaultPath() async {
  final custom = Platform.environment['WORK_VAULT_PATH'];
  if (custom != null && custom.isNotEmpty) return custom;
  final dir = await getApplicationSupportDirectory();
  return p.join(dir.path, 'work_vault.vault');
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // WORK_VAULT_DEMO=1 fills a brand-new vault with fake entries (debug only).
  final demo = kDebugMode && Platform.environment['WORK_VAULT_DEMO'] == '1';
  runApp(WorkVaultApp(
    session: VaultSession(await resolveVaultPath()),
    seedDemo: demo,
  ));
}
