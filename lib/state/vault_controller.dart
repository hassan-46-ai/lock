import 'dart:async';

import 'package:flutter/foundation.dart';

import '../security/clipboard_port.dart';
import '../settings/app_settings.dart';
import '../sync/sync_engine.dart';
import '../vault/csv_import.dart';
import '../vault/models.dart';
import '../vault/vault_service.dart';

enum SyncState { idle, syncing, offline, error }

/// UI-facing facade over the unlocked vault: CRUD, copy, and background sync
/// status. Every change triggers a (debounced) sync.
class VaultController extends ChangeNotifier {
  final VaultService service;
  final SyncEngine? engine;
  final ClipboardPort clipboard;
  final SettingsController settings;
  final Duration debounce;

  SyncState syncState = SyncState.idle;
  DateTime? lastSync;
  int pending = 0;
  int conflictsResolved = 0;
  String? syncMessage;

  Timer? _timer;
  Future<SyncReport?>? _inFlight;
  bool _again = false;
  bool _disposed = false;

  VaultController({
    required this.service,
    this.engine,
    required this.clipboard,
    required this.settings,
    this.debounce = const Duration(milliseconds: 1500),
  });

  // ---------- read ----------
  List<EntrySummary> list({String query = ''}) => service.list(query: query);
  VaultStats stats() => service.stats();
  Future<VaultEntry> reveal(String id) => service.reveal(id);
  Future<List<HistoryItem>> history(String id) => service.history(id);
  Future<VaultEntry> revealVersion(String id, int v) =>
      service.revealVersion(id, v);
  List<String> get corruptRecordIds => service.corruptRecordIds;

  // ---------- write ----------
  Future<String> create({
    required String name,
    String username = '',
    required String password,
    String notes = '',
  }) => _changed(
    () => service.create(
      name: name,
      username: username,
      password: password,
      notes: notes,
    ),
  );

  Future<void> update(
    String id, {
    String? name,
    String? username,
    String? password,
    String? notes,
  }) => _changed(
    () => service.update(
      id,
      name: name,
      username: username,
      password: password,
      notes: notes,
    ),
  );

  Future<ImportSummary> importPasswords(List<ImportRow> rows) =>
      _changed(() => importInto(service, rows));

  Future<void> delete(String id) => _changed(() => service.delete(id));
  Future<void> restore(String id, int version) =>
      _changed(() => service.restore(id, version));

  Future<int> historyLimit() => service.getHistoryLimit();
  Future<void> setHistoryLimit(int n) =>
      _changed(() => service.setHistoryLimit(n));

  Future<void> copyPassword(String id) async {
    final e = await service.reveal(id);
    await clipboard.copy(
      e.password,
      clearAfterSeconds: settings.clipboardClearSeconds,
    );
  }

  Future<void> copyText(String text) =>
      clipboard.copy(text, clearAfterSeconds: settings.clipboardClearSeconds);

  Future<T> _changed<T>(Future<T> Function() f) async {
    final r = await f();
    _notify();
    requestSync();
    return r;
  }

  // ---------- sync ----------
  bool get syncEnabled => engine != null;

  void start() {
    if (syncEnabled) unawaited(syncNow());
  }

  void requestSync() {
    if (!syncEnabled) return;
    _timer?.cancel();
    _timer = Timer(debounce, () => unawaited(syncNow()));
  }

  /// Call when connectivity returns.
  void onOnline() => requestSync();

  /// If a sync is already running, a follow-up run is queued so that changes
  /// made after it started are included. The returned future completes with the
  /// result of the LAST run, so "pending" is never stale.
  Future<SyncReport?> syncNow() {
    if (_disposed || engine == null) return Future.value(null);
    final running = _inFlight;
    if (running != null) {
      _again = true;
      return running;
    }
    return _inFlight = _loop();
  }

  Future<SyncReport?> _loop() async {
    SyncReport? last;
    try {
      do {
        _again = false;
        last = await _doSync();
      } while (_again && !_disposed);
    } finally {
      _inFlight = null;
    }
    return last;
  }

  Future<SyncReport?> _doSync() async {
    syncState = SyncState.syncing;
    _notify();
    SyncReport? report;
    try {
      report = await engine!.sync();
      if (_disposed) return report;
      await service.reload();
      pending = report.pending;
      conflictsResolved += report.conflicts;
      if (report.offline) {
        syncState = SyncState.offline;
        syncMessage =
            'Offline. Changes are saved on this device and will sync later.';
      } else {
        syncState = SyncState.idle;
        syncMessage = null;
        if (!report.skippedLocked) lastSync = DateTime.now();
      }
    } catch (_) {
      syncState = SyncState.error;
      syncMessage = 'Sync failed. Will retry.';
    } finally {
      _notify();
    }
    return report;
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    service.lock(); // wipes the in-memory vault key and the search index
    super.dispose();
  }
}
