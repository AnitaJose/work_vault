// Keyboard shortcuts that follow the platform: Cmd on macOS, Ctrl elsewhere.
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// True on macOS, where app shortcuts use the Command (⌘) key.
bool get usesCommandKey => defaultTargetPlatform == TargetPlatform.macOS;

/// Cmd+[key] on macOS, Ctrl+[key] everywhere else.
SingleActivator primaryShortcut(LogicalKeyboardKey key) =>
    SingleActivator(key, control: !usesCommandKey, meta: usesCommandKey);

/// How to show the shortcut in hints and tooltips, e.g. "⌘K" or "Ctrl+K".
String shortcutLabel(String letter) =>
    usesCommandKey ? '⌘$letter' : 'Ctrl+$letter';
