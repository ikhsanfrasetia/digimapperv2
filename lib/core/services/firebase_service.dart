import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import '../../firebase_options.dart';

/// Service wrapper for safely initializing Firebase in DigiMapper.
///
/// Designed with an offline-first philosophy:
/// - Firebase initialization is guarded and non-fatal.
/// - If Firebase fails or is unavailable (e.g. offline, unsupported platform in test),
///   the app will continue to boot smoothly without crashing or blocking GIS features.
class FirebaseService {
  static bool _isInitialized = false;
  static Object? _initError;

  /// Returns `true` if Firebase was successfully initialized.
  static bool get isInitialized => _isInitialized;

  /// Returns the error encountered during initialization, if any.
  static Object? get initError => _initError;

  /// Safely initializes Firebase.
  ///
  /// This method will never throw an uncaught exception.
  static Future<bool> initialize({FirebaseOptions? options}) async {
    if (_isInitialized) return true;

    try {
      final opts = options ?? DefaultFirebaseOptions.currentPlatform;
      await Firebase.initializeApp(options: opts);
      _isInitialized = true;
      _initError = null;
      if (kDebugMode) {
        debugPrint('[FirebaseService] Firebase successfully initialized.');
      }
      return true;
    } catch (e, stackTrace) {
      _initError = e;
      _isInitialized = false;
      if (kDebugMode) {
        debugPrint('[FirebaseService] Non-fatal Firebase initialization failure: $e');
        debugPrint(stackTrace.toString());
      }
      return false;
    }
  }

  /// Resets the internal state (intended exclusively for testing).
  @visibleForTesting
  static void resetForTesting({bool isInitialized = false, Object? initError}) {
    _isInitialized = isInitialized;
    _initError = initError;
  }
}
