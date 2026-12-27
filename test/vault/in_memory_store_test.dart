import 'package:lock/vault/in_memory_store.dart';

import 'store_contract.dart';

void main() {
  runStoreContract('InMemoryVaultStore', () async => InMemoryVaultStore());
}
