import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import '../../../core/services/firebase_service.dart';
import '../domain/services/offline_entitlement_service.dart';

/// Repository wrapping Firebase Authentication.
///
/// Security constraints:
/// - Never logs user passwords or raw auth tokens.
/// - Handles exceptions gracefully and translates them into user-friendly messages.
class AuthRepository {
  final FirebaseAuth? _customAuth;

  AuthRepository({FirebaseAuth? firebaseAuth}) : _customAuth = firebaseAuth;

  FirebaseAuth? get _auth {
    if (_customAuth != null) return _customAuth;
    if (FirebaseService.isInitialized) {
      try {
        return FirebaseAuth.instance;
      } catch (_) {
        return null;
      }
    }
    return null;
  }

  /// Stream of user auth state changes (including email verification and reload updates).
  Stream<User?> get authStateChanges {
    final auth = _auth;
    if (auth == null) return Stream.value(null);
    try {
      return auth.userChanges();
    } catch (_) {
      return Stream.value(null);
    }
  }

  /// Currently authenticated user.
  User? get currentUser => _auth?.currentUser;

  /// Signs up a new user with email and password.
  Future<UserCredential> signUp({
    required String email,
    required String password,
    String? displayName,
  }) async {
    final auth = _auth;
    if (auth == null) {
      throw Exception('Layanan Firebase Auth belum diinisialisasi.');
    }

    try {
      final credential = await auth.createUserWithEmailAndPassword(
        email: email.trim(),
        password: password,
      );

      if (displayName != null && displayName.isNotEmpty) {
        await credential.user?.updateDisplayName(displayName.trim());
      }

      // Automatically dispatch email verification on registration
      await credential.user?.sendEmailVerification();
      return credential;
    } on FirebaseAuthException catch (e) {
      if (kDebugMode) {
        debugPrint('[AuthRepository] Sign up error code: ${e.code}');
      }
      throw _mapAuthException(e);
    } catch (e) {
      throw Exception('Gagal melakukan pendaftaran: $e');
    }
  }

  /// Signs in an existing user with email and password.
  Future<UserCredential> signIn({
    required String email,
    required String password,
  }) async {
    final auth = _auth;
    if (auth == null) {
      throw Exception('Layanan Firebase Auth belum diinisialisasi.');
    }

    try {
      final credential = await auth.signInWithEmailAndPassword(
        email: email.trim(),
        password: password,
      );
      return credential;
    } on FirebaseAuthException catch (e) {
      if (kDebugMode) {
        debugPrint('[AuthRepository] Sign in error code: ${e.code}');
      }
      throw _mapAuthException(e);
    } catch (e) {
      throw Exception('Gagal masuk ke akun: $e');
    }
  }

  /// Signs out the current user and purges local cached entitlement to prevent cross-user leakage.
  Future<void> signOut() async {
    final auth = _auth;
    if (auth == null) return;

    try {
      try {
        final entitlementService = OfflineEntitlementService();
        await entitlementService.clearEntitlementCache();
      } catch (e) {
        if (kDebugMode) {
          debugPrint('[AuthRepository] Failed to clear entitlement cache on sign out: $e');
        }
      }
      await auth.signOut();
    } catch (e) {
      if (kDebugMode) {
        debugPrint('[AuthRepository] Sign out error: $e');
      }
      throw Exception('Gagal keluar dari akun: $e');
    }
  }

  /// Sends email verification to the currently logged in user.
  Future<void> sendEmailVerification() async {
    final auth = _auth;
    final user = auth?.currentUser;
    if (user != null && !user.emailVerified) {
      await user.sendEmailVerification();
    }
  }

  /// Reloads user profile to refresh emailVerified state and forces ID Token refresh for Security Rules.
  Future<User?> reloadCurrentUser() async {
    final auth = _auth;
    final user = auth?.currentUser;
    if (user != null) {
      await user.reload();
      await user.getIdToken(true);
      return auth?.currentUser;
    }
    return null;
  }

  /// Sends password reset email.
  Future<void> sendPasswordResetEmail(String email) async {
    final auth = _auth;
    if (auth == null) {
      throw Exception('Layanan Firebase Auth belum diinisialisasi.');
    }

    try {
      await auth.sendPasswordResetEmail(email: email.trim());
    } on FirebaseAuthException catch (e) {
      throw _mapAuthException(e);
    }
  }

  String _mapAuthException(FirebaseAuthException e) {
    switch (e.code) {
      case 'user-not-found':
        return 'Akun dengan email ini tidak ditemukan.';
      case 'wrong-password':
      case 'invalid-credential':
        return 'Kata sandi salah atau kredensial tidak valid.';
      case 'email-already-in-use':
        return 'Email ini sudah terdaftar. Silakan masuk.';
      case 'invalid-email':
        return 'Format email tidak valid.';
      case 'weak-password':
        return 'Kata sandi terlalu lemah (minimal 6 karakter).';
      case 'user-disabled':
        return 'Akun ini telah dinonaktifkan oleh administrator.';
      case 'too-many-requests':
        return 'Terlalu banyak percobaan. Harap tunggu beberapa saat.';
      case 'network-request-failed':
        return 'Koneksi internet bermasalah. Periksa jaringan Anda.';
      case 'configuration-not-found':
      case 'CONFIGURATION_NOT_FOUND':
        return 'Penyedia otentikasi Email/Password belum diaktifkan di Firebase Console.';
      default:
        return e.message ?? 'Terjadi kesalahan otentikasi (${e.code}).';
    }
  }
}
