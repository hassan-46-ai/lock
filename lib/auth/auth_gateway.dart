class AuthUser {
  final String uid;
  final String? email;
  const AuthUser(this.uid, this.email);
}

class AuthFailure implements Exception {
  final String message;
  const AuthFailure(this.message);
  @override
  String toString() => message;
}

/// Sign-in provider (Firebase Authentication in the app, a fake in tests).
abstract class AuthGateway {
  /// Emits the current user on listen, then on every sign-in / sign-out.
  Stream<AuthUser?> get userChanges;
  Future<void> signIn(String email, String password);
  Future<void> register(String email, String password);
  Future<void> sendPasswordReset(String email);
  Future<void> signOut();
}
