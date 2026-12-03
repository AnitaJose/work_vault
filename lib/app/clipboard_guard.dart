// Copies secrets and clears them from the clipboard again after a while.
import 'dart:async';

import 'package:flutter/services.dart';

class ClipboardGuard {
  ClipboardGuard({this.clearAfter = const Duration(seconds: 30)});

  final Duration clearAfter;
  Timer? _timer;
  String? _pending; // the secret we put on the clipboard

  /// Copies [text] and schedules the clipboard to be cleared.
  Future<void> copySecret(String text) async {
    await Clipboard.setData(ClipboardData(text: text));
    _pending = text;
    _timer?.cancel();
    _timer = Timer(clearAfter, clearNow);
  }

  /// Clears the clipboard now, but only if it still holds what we copied, so
  /// something you copied yourself in the meantime is left alone.
  Future<void> clearNow() async {
    final pending = _pending;
    _timer?.cancel();
    _timer = null;
    _pending = null;
    if (pending == null) return;
    final current = await Clipboard.getData(Clipboard.kTextPlain);
    if (current?.text == pending) {
      await Clipboard.setData(const ClipboardData(text: ''));
    }
  }

  bool get hasPending => _pending != null;

  void dispose() => _timer?.cancel();
}
