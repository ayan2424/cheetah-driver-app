import 'dart:async';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// [SessionStore] manages hardware-isolated persistence of bearer authentication tokens.
///
/// Security Architecture:
/// - Android: Tokens are encrypted using Android Keystore provider (AES-256 GCM) with RSA key wrapping.
/// - iOS: Tokens are stored inside the hardware-backed iOS Keychain (`kSecClassGenericPassword`).
///
/// Plain Storage Isolation:
/// Plain [SharedPreferences] is strictly restricted to non-sensitive UI configuration (e.g. theme preference,
/// UI language selection, display names). Bearer tokens are NEVER stored in plaintext XML/plist files,
/// protecting drivers against credential harvesting via rooted device file exploration or ADB backup extraction.
///
/// Failure Behaviour:
/// Every operation is exception-safe and time-bounded. Secure storage can
/// legitimately fail — most notably on unsigned iOS simulator builds, where
/// the Keychain entitlement is missing and reads/writes throw. Such a
/// failure must never kill login, startup or logout silently: callers get a
/// clear result (`''` / `false`) and can keep the session in memory only,
/// warning the rider that they will need to sign in again after closing the
/// app. The token is still never downgraded to plaintext storage.
///
/// Server-Side Token Lifecycle:
/// On login, the backend issues an unhashed token string to the client while storing its SHA-256 digest
/// (`users.api_token_hash`) with a 30-day validity window (`users.api_token_expires_at`).
/// When making API calls, the client supplies the bearer token; the server hashes it in constant time
/// to perform zero-knowledge matching.
class SessionStore {
  SessionStore._();

  static const _tokenKey = 'api_token';
  static const _legacyTokenKey = 'api_token';
  static final FlutterSecureStorage _secureStorage = FlutterSecureStorage();

  /// Secure storage should answer in milliseconds; if it hangs (broken
  /// Keychain/Keystore), fail fast instead of freezing login forever.
  static const _opTimeout = Duration(seconds: 5);

  /// Retrieves the active bearer token from hardware secure storage.
  ///
  /// Includes automatic one-time migration for legacy installs that previously
  /// stored tokens in plain SharedPreferences before the security upgrade.
  /// Returns `''` when no token is stored or secure storage is unavailable;
  /// never throws.
  static Future<String> readToken() async {
    try {
      final secureToken =
          await _secureStorage.read(key: _tokenKey).timeout(_opTimeout);
      if (secureToken != null && secureToken.isNotEmpty) {
        return secureToken;
      }
    } catch (_) {
      // Secure storage unavailable (e.g. unsigned iOS simulator build
      // without Keychain entitlement). Fall through to the legacy check
      // instead of dying silently during startup.
    }

    try {
      // One-time automatic migration for legacy client installations.
      final prefs = await SharedPreferences.getInstance();
      final legacyToken = prefs.getString(_legacyTokenKey) ?? '';
      if (legacyToken.isNotEmpty) {
        final migrated = await writeToken(legacyToken);
        if (migrated) {
          await prefs.remove(_legacyTokenKey);
        }
      }
      return legacyToken;
    } catch (_) {
      return '';
    }
  }

  /// Securely writes the newly acquired bearer token into Keystore/Keychain
  /// and purges any residual legacy keys from plaintext preferences.
  ///
  /// Returns `true` when the token was persisted. Returns `false` when
  /// secure storage is unavailable — the caller should keep the session in
  /// memory only and warn the rider; the token is never written to
  /// plaintext storage as a fallback. Never throws.
  static Future<bool> writeToken(String token) async {
    try {
      await _secureStorage
          .write(key: _tokenKey, value: token)
          .timeout(_opTimeout);
    } catch (_) {
      return false;
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_legacyTokenKey);
    } catch (_) {
      // Token is safely in secure storage; a stale legacy key cleanup
      // failure must not report the whole write as failed.
    }
    return true;
  }

  /// Completely wipes the stored authentication token from the secure enclave.
  /// Invoked during intentional driver logout or server-triggered 401 session expiry.
  /// Never throws, so logout can always finish clearing the session.
  static Future<void> clearToken() async {
    try {
      await _secureStorage.delete(key: _tokenKey).timeout(_opTimeout);
    } catch (_) {
      // Nothing else we can do if the enclave is unreachable; the
      // in-memory session is cleared by the caller regardless.
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_legacyTokenKey);
    } catch (_) {}
  }
}
