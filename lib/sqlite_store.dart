import 'dart:convert';

import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import 'crypto_service.dart';
import 'record_crypto.dart';
import 'vault_store.dart';

/// SQLite-backed [VaultStore]. Every column holding secrets contains
/// AES-GCM ciphertext only. `secure_delete` makes SQLite overwrite deleted
/// pages so old ciphertext is not left behind in free space.
class SqliteVaultStore implements VaultStore {
  final Database _db;
  SqliteVaultStore._(this._db);

  static Future<SqliteVaultStore> open(DatabaseFactory factory, String path) async {
    final db = await factory.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: 1,
        singleInstance: false,
        onConfigure: (db) async {
          await db.rawQuery('PRAGMA secure_delete = ON');
        },
        onCreate: (db, _) async {
          await db.execute('''
            CREATE TABLE records(
              id TEXT PRIMARY KEY,
              current_version INTEGER NOT NULL,
              created_at INTEGER NOT NULL,
              updated_at INTEGER NOT NULL,
              deleted INTEGER NOT NULL DEFAULT 0,
              deleted_at INTEGER)''');
          await db.execute('''
            CREATE TABLE record_versions(
              record_id TEXT NOT NULL,
              version INTEGER NOT NULL,
              payload TEXT NOT NULL,
              dek TEXT NOT NULL,
              created_at INTEGER NOT NULL,
              PRIMARY KEY(record_id, version))''');
          await db.execute('''
            CREATE TABLE outbox(
              record_id TEXT PRIMARY KEY,
              op TEXT NOT NULL,
              version INTEGER NOT NULL,
              queued_at INTEGER NOT NULL)''');
          await db.execute(
              'CREATE TABLE meta(key TEXT PRIMARY KEY, value TEXT NOT NULL)');
        },
      ),
    );
    return SqliteVaultStore._(db);
  }

  /// App database: <databases dir>/vault.db
  static Future<SqliteVaultStore> openDefault() async =>
      open(databaseFactory, p.join(await getDatabasesPath(), 'vault.db'));

  // ---- helpers ----

  Map<String, Object?> _versionRow(SealedRecord s, int now) => {
        'record_id': s.recordId,
        'version': s.version,
        'payload': jsonEncode(s.payload.toJson()),
        'dek': jsonEncode(s.wrappedDek.toJson()),
        'created_at': now,
      };

  SealedRecord _sealed(Map<String, Object?> r) => SealedRecord(
        recordId: r['record_id'] as String,
        version: r['version'] as int,
        payload: EncryptedBlob.fromJson(
            jsonDecode(r['payload'] as String) as Map<String, dynamic>),
        wrappedDek: EncryptedBlob.fromJson(
            jsonDecode(r['dek'] as String) as Map<String, dynamic>),
      );

  RecordMeta _meta(Map<String, Object?> r) => RecordMeta(
        id: r['id'] as String,
        currentVersion: r['current_version'] as int,
        createdAt: r['created_at'] as int,
        updatedAt: r['updated_at'] as int,
        deleted: (r['deleted'] as int) == 1,
        deletedAt: r['deleted_at'] as int?,
      );

  Future<void> _queue(DatabaseExecutor ex, String id, OutboxOp op, int version,
      int now) async {
    await ex.insert(
        'outbox',
        {'record_id': id, 'op': op.name, 'version': version, 'queued_at': now},
        conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<void> _prune(DatabaseExecutor ex, String id, int keep) async {
    await ex.rawDelete(
        'DELETE FROM record_versions WHERE record_id = ? AND version NOT IN '
        '(SELECT version FROM record_versions WHERE record_id = ? '
        'ORDER BY version DESC LIMIT ?)',
        [id, id, keep + 1]);
  }

  // ---- VaultStore ----

  @override
  Future<void> insertRecord(SealedRecord first, {required int now}) async {
    if (first.version != 1) {
      throw const StoreConflictException('First version must be 1');
    }
    await _db.transaction((txn) async {
      final ex = await txn.query('records',
          columns: ['id'], where: 'id = ?', whereArgs: [first.recordId]);
      if (ex.isNotEmpty) {
        throw StoreConflictException('Record exists: ${first.recordId}');
      }
      await txn.insert('records', {
        'id': first.recordId,
        'current_version': 1,
        'created_at': now,
        'updated_at': now,
        'deleted': 0,
      });
      await txn.insert('record_versions', _versionRow(first, now));
      await _queue(txn, first.recordId, OutboxOp.upsert, 1, now);
    });
  }

  @override
  Future<void> addVersion(SealedRecord next,
      {required int now, required int keepHistory}) async {
    await _db.transaction((txn) async {
      final rows = await txn
          .query('records', where: 'id = ?', whereArgs: [next.recordId]);
      if (rows.isEmpty || (rows.first['deleted'] as int) == 1) {
        throw StoreConflictException('No live record: ${next.recordId}');
      }
      final cur = rows.first['current_version'] as int;
      if (next.version != cur + 1) {
        throw StoreConflictException(
            'Expected version ${cur + 1}, got ${next.version}');
      }
      await txn.insert('record_versions', _versionRow(next, now));
      await txn.update('records',
          {'current_version': next.version, 'updated_at': now},
          where: 'id = ?', whereArgs: [next.recordId]);
      await _prune(txn, next.recordId, keepHistory);
      await _queue(txn, next.recordId, OutboxOp.upsert, next.version, now);
    });
  }

  @override
  Future<void> tombstone(String id, {required int now}) async {
    await _db.transaction((txn) async {
      final rows = await txn.query('records', where: 'id = ?', whereArgs: [id]);
      if (rows.isEmpty || (rows.first['deleted'] as int) == 1) {
        throw StoreConflictException('No live record: $id');
      }
      final v = (rows.first['current_version'] as int) + 1;
      await txn
          .delete('record_versions', where: 'record_id = ?', whereArgs: [id]);
      await txn.update(
          'records',
          {
            'current_version': v,
            'updated_at': now,
            'deleted': 1,
            'deleted_at': now,
          },
          where: 'id = ?',
          whereArgs: [id]);
      await _queue(txn, id, OutboxOp.delete, v, now);
    });
  }

  @override
  Future<RecordMeta?> getMeta(String id) async {
    final r = await _db.query('records', where: 'id = ?', whereArgs: [id]);
    return r.isEmpty ? null : _meta(r.first);
  }

  @override
  Future<List<RecordMeta>> listMeta({bool includeDeleted = false}) async {
    final r = await _db.query('records',
        where: includeDeleted ? null : 'deleted = 0', orderBy: 'created_at ASC');
    return r.map(_meta).toList();
  }

  @override
  Future<SealedRecord?> getCurrent(String id) async {
    final m = await getMeta(id);
    if (m == null || m.deleted) return null;
    return getVersion(id, m.currentVersion);
  }

  @override
  Future<SealedRecord?> getVersion(String id, int version) async {
    final r = await _db.query('record_versions',
        where: 'record_id = ? AND version = ?', whereArgs: [id, version]);
    return r.isEmpty ? null : _sealed(r.first);
  }

  @override
  Future<List<VersionInfo>> listVersions(String id) async {
    final r = await _db.query('record_versions',
        columns: ['version', 'created_at'],
        where: 'record_id = ?',
        whereArgs: [id],
        orderBy: 'version DESC');
    return r
        .map((x) => VersionInfo(x['version'] as int, x['created_at'] as int))
        .toList();
  }

  @override
  Future<int> getHistoryLimit() async {
    final r = await _db.query('meta',
        where: 'key = ?', whereArgs: ['history_limit']);
    return r.isEmpty
        ? VaultStore.defaultHistoryLimit
        : int.parse(r.first['value'] as String);
  }

  @override
  Future<void> setHistoryLimit(int limit) async {
    if (limit < 0 || limit > VaultStore.maxHistoryLimit) {
      throw ArgumentError('History limit must be 0..${VaultStore.maxHistoryLimit}');
    }
    await _db.transaction((txn) async {
      await txn.insert('meta', {'key': 'history_limit', 'value': '$limit'},
          conflictAlgorithm: ConflictAlgorithm.replace);
      final ids = await txn.query('records',
          columns: ['id'], where: 'deleted = 0');
      for (final row in ids) {
        await _prune(txn, row['id'] as String, limit);
      }
    });
  }

  @override
  Future<List<OutboxItem>> pendingOutbox() async {
    final r = await _db.query('outbox', orderBy: 'queued_at ASC');
    return r
        .map((x) => OutboxItem(
            x['record_id'] as String,
            OutboxOp.values.byName(x['op'] as String),
            x['version'] as int,
            x['queued_at'] as int))
        .toList();
  }

  @override
  Future<void> ackOutbox(String recordId, int version) async {
    await _db.delete('outbox',
        where: 'record_id = ? AND version = ?', whereArgs: [recordId, version]);
  }

  @override
  Future<void> close() => _db.close();
}
