import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'clipboard_guard.dart';
import 'home_screen.dart';
import 'theme.dart';
import 'unlock_screen.dart';
import 'url_opener.dart';
import 'vault_session.dart';

/// Lock after this long without any mouse or keyboard activity.
const defaultIdleTimeout = Duration(minutes: 5);

class WorkVaultApp extends StatefulWidget {
  const WorkVaultApp({
    super.key,
    required this.session,
    this.seedDemo = false,
    this.idleTimeout = defaultIdleTimeout,
    this.clipboard,
    this.openUrl = launchInBrowser,
  });
  final VaultSession session;

  /// Fill an empty vault with fake demo entries (debug builds only).
  final bool seedDemo;
  final Duration idleTimeout;

  /// Handles copied passwords; a default (30 s clear) is made if omitted.
  final ClipboardGuard? clipboard;

  /// Opens links in the browser (replaced in tests).
  final UrlOpener openUrl;

  @override
  State<WorkVaultApp> createState() => _WorkVaultAppState();
}

class _WorkVaultAppState extends State<WorkVaultApp> {
  final _navKey = GlobalKey<NavigatorState>();
  late final ClipboardGuard _clip = widget.clipboard ?? ClipboardGuard();
  Timer? _idle;

  @override
  void initState() {
    super.initState();
    widget.session.addListener(_onSession);
    HardwareKeyboard.instance.addHandler(_onKey);
    _resetIdle();
  }

  @override
  void dispose() {
    widget.session.removeListener(_onSession);
    HardwareKeyboard.instance.removeHandler(_onKey);
    _idle?.cancel();
    if (widget.clipboard == null) _clip.dispose();
    super.dispose();
  }

  bool _onKey(KeyEvent _) {
    _resetIdle();
    return false; // never swallow the key
  }

  /// Restarts the idle countdown (only runs while unlocked).
  void _resetIdle() {
    _idle?.cancel();
    if (widget.session.state != SessionState.unlocked) return;
    _idle = Timer(widget.idleTimeout, widget.session.lock);
  }

  void _onSession() {
    if (widget.session.state == SessionState.unlocked) {
      _resetIdle();
    } else {
      _idle?.cancel();
      _clip.clearNow(); // a copied password must not outlive the session
      // Close any open dialog so nothing sensitive stays on screen.
      _navKey.currentState?.popUntil((r) => r.isFirst);
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = widget.session;
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) => _resetIdle(),
      onPointerMove: (_) => _resetIdle(),
      onPointerHover: (_) => _resetIdle(),
      onPointerSignal: (_) => _resetIdle(),
      child: MaterialApp(
        navigatorKey: _navKey,
        title: 'Work Vault',
        theme: buildTheme(),
        debugShowCheckedModeBanner: false,
        // Rebuilds whenever the session changes (locked / unlocked).
        home: ListenableBuilder(
          listenable: session,
          builder: (context, _) => session.state == SessionState.unlocked
              ? HomeScreen(
                  session: session,
                  seedDemo: widget.seedDemo,
                  clipboard: _clip,
                  openUrl: widget.openUrl,
                )
              : UnlockScreen(key: ValueKey(session.state), session: session),
        ),
      ),
    );
  }
}
