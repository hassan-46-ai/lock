import 'remote_models.dart';

/// The server rejected a write because its version is not the one we expected.
class PushRejected implements Exception {
  final String recordId;
  const PushRejected(this.recordId);
  @override
  String toString() => 'PushRejected: $recordId';
}

/// Network or backend temporarily unreachable.
class RemoteUnavailable implements Exception {
  final String message;
  const RemoteUnavailable([this.message = 'Remote unavailable']);
  @override
  String toString() => 'RemoteUnavailable: $message';
}

/// Cloud side of the vault. Implemented by [FirestoreRemoteVault]; tests use an
/// in-memory implementation with the same semantics.
abstract class RemoteVault {
  Future<KeyBundles?> fetchKeyBundles();

  /// Creates the key bundles. Must fail if they already exist.
  Future<void> putKeyBundles(KeyBundles bundles);

  /// Records whose server commit time is later than [cursor] (microseconds).
  Future<RemoteChanges> fetchChanges(int cursor);

  /// Writes [record] only if the server copy is at [expectedRemoteVersion]
  /// (0 = must not exist yet). Otherwise throws [PushRejected].
  Future<void> push(RemoteRecord record, {required int expectedRemoteVersion});
}
