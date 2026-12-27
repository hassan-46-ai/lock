/// List/search view. Deliberately has NO password field.
class EntrySummary {
  final String id;
  final String name;
  final String username;
  final int version;
  final int createdAt; // epoch ms, UTC
  final int updatedAt;
  final bool weak;
  const EntrySummary({
    required this.id,
    required this.name,
    required this.username,
    required this.version,
    required this.createdAt,
    required this.updatedAt,
    this.weak = false,
  });
}

/// Fully decrypted entry. Short-lived: show it, then drop the reference.
class VaultEntry {
  final String id;
  final String name;
  final String username;
  final String password;
  final String notes;
  final int version;
  final int createdAt;
  final int updatedAt; // when this version was written
  const VaultEntry({
    required this.id,
    required this.name,
    required this.username,
    required this.password,
    required this.notes,
    required this.version,
    required this.createdAt,
    required this.updatedAt,
  });
}

class HistoryItem {
  final int version;
  final int createdAt;
  final bool isCurrent;
  const HistoryItem({
    required this.version,
    required this.createdAt,
    required this.isCurrent,
  });
}

class VaultStats {
  final int total;
  final int weakCount;
  final int reusedCount;
  final int healthScore; // 0..100
  final List<EntrySummary> recentlyAdded;
  final List<EntrySummary> recentlyModified;
  const VaultStats({
    required this.total,
    required this.weakCount,
    required this.reusedCount,
    required this.healthScore,
    required this.recentlyAdded,
    required this.recentlyModified,
  });
}

class VaultException implements Exception {
  final String message;
  const VaultException(this.message);
  @override
  String toString() => 'VaultException: $message';
}

class VaultLockedException extends VaultException {
  const VaultLockedException() : super('Vault is locked');
}

class EntryNotFoundException extends VaultException {
  const EntryNotFoundException(String id) : super('Entry not found: $id');
}
