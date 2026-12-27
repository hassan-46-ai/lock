String formatDateTime(int epochMs) {
  final d = DateTime.fromMillisecondsSinceEpoch(epochMs, isUtc: true).toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${d.year}-${two(d.month)}-${two(d.day)} ${two(d.hour)}:${two(d.minute)}';
}

String timeAgo(DateTime t) {
  final s = DateTime.now().difference(t).inSeconds;
  if (s < 10) return 'just now';
  if (s < 60) return '$s s ago';
  if (s < 3600) return '${s ~/ 60} min ago';
  if (s < 86400) return '${s ~/ 3600} h ago';
  return '${s ~/ 86400} d ago';
}

String autoLockLabel(int seconds) {
  if (seconds == 0) return 'When I leave the app';
  if (seconds < 3600) return 'After ${seconds ~/ 60} min';
  return 'After ${seconds ~/ 3600} h';
}

String clipboardLabel(int seconds) =>
    seconds == 0 ? 'Never' : 'After $seconds s';
