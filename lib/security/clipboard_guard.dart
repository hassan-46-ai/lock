import 'dart:async';

import 'package:flutter/services.dart';

import 'clipboard_port.dart';

/// Copies secrets to the clipboard and clears them after a delay.
class ClipboardGuard implements ClipboardPort {
  Timer? _timer;
  String? _last;

  @override
  Future<void> copy(String text, {required int clearAfterSeconds}) async {
    _timer?.cancel();
    _last = text;
    await Clipboard.setData(ClipboardData(text: text));
    if (clearAfterSeconds > 0) {
      _timer = Timer(Duration(seconds: clearAfterSeconds), clear);
    }
  }

  /// Clears the clipboard if it still holds what we put there.
  @override
  Future<void> clear() async {
    _timer?.cancel();
    final mine = _last;
    _last = null;
    if (mine == null) return;
    try {
      final current = (await Clipboard.getData(Clipboard.kTextPlain))?.text;
      if (current == null || current == mine) {
        await Clipboard.setData(const ClipboardData(text: ''));
      }
    } catch (_) {
      await Clipboard.setData(const ClipboardData(text: ''));
    }
  }
}
