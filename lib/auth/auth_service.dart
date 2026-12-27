import 'package:firebase_auth/firebase_auth.dart';

import 'auth_gateway.dart';

/// Firebase Authentication with friendly error messages.
class AuthService implements AuthGateway {
  final FirebaseAuth _auth;
  AuthService([FirebaseAuth? auth]) : _auth = auth ?? FirebaseAuth.instance;

  static const int minPasswordLength = 10;

  @override
  Stream<AuthUser?> get userChanges => _auth.authStateChanges().map(
    (u) => u == null ? null : AuthUser(u.uid, u.email),
  );

  @override
  Future<void> signIn(String email, String password) => _wrap(
    () => _auth.signInWithEmailAndPassword(
      email: email.trim(),
      password: password,
    ),
  );

  @override
  Future<void> register(String email, String password) async {
    if (password.length < minPasswordLength) {
      throw const AuthFailure(
        'Use at least $minPasswordLength characters for your account password.',
      );
    }
    await _wrap(
      () => _auth.createUserWithEmailAndPassword(
        email: email.trim(),
        password: password,
      ),
    );
  }

  @override
  Future<void> sendPasswordReset(String email) =>
      _wrap(() => _auth.sendPasswordResetEmail(email: email.trim()));

  @override
  Future<void> signOut() => _auth.signOut();

  Future<void> _wrap(Future<Object?> Function() f) async {
    try {
      await f();
    } on FirebaseAuthException catch (e) {
      throw AuthFailure(_message(e.code));
    }
  }

  String _message(String code) {
    switch (code) {
      case 'invalid-email':
        return 'That email address is not valid.';
      case 'user-disabled':
        return 'This account has been disabled.';
      case 'user-not-found':
      case 'wrong-password':
      case 'invalid-credential':
        return 'Incorrect email or password.';
      case 'email-already-in-use':
        return 'An account with this email already exists.';
      case 'weak-password':
        return 'That password is too weak.';
      case 'too-many-requests':
        return 'Too many attempts. Please wait a moment and try again.';
      case 'network-request-failed':
        return 'No internet connection.';
      default:
        return 'Authentication failed ($code).';
    }
  }
}
