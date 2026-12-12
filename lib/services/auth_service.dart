import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';

import '../config/google_config.dart';
import '../models/user_profile.dart';
import 'backend_api.dart';
import 'subscription_service.dart';

/// Giriş: e-posta + şifre veya Google hesabı. Kullanıcılar SQL Server'daki
/// Kullanicilar tablosunda tutulur; şifreler sunucuda PBKDF2 ile özetlenir.
class AppAuthService {
  static UserProfile _profile(Map<String, dynamic> m) => UserProfile(
    fullName: m['adSoyad'] as String? ?? 'Kullanıcı',
    email: m['eposta'] as String? ?? '',
  );

  static GoogleSignIn? _google;
  static GoogleSignIn get _googleSignIn => _google ??= GoogleSignIn(
    scopes: const ['email', 'profile'],
    // Web'de clientId, Android'de serverClientId (idToken almak için) gerekir.
    clientId: kIsWeb ? googleWebClientId : null,
    serverClientId: kIsWeb ? null : googleWebClientId,
  );

  static bool get googleConfigured => googleWebClientId.isNotEmpty;

  static Future<UserProfile?> currentUserProfile() async {
    final user = await BackendApi.instance.me();
    return user == null ? null : _profile(user);
  }

  static Future<UserProfile?> signInWithEmail({
    required String email,
    required String password,
  }) async =>
      _profile(await BackendApi.instance.login(email.trim(), password));

  static Future<UserProfile?> registerWithEmail({
    required String fullName,
    required String email,
    required String password,
  }) async => _profile(
    await BackendApi.instance.register(fullName, email.trim(), password),
  );

  /// Google hesabı seçtirir; kullanıcı vazgeçerse null döner.
  static Future<UserProfile?> signInWithGoogle() async {
    if (!googleConfigured) {
      throw BackendException(
        'Google ile giriş henüz ayarlanmadı: Google Cloud\'dan alınan istemci '
        'kimliği lib/config/google_config.dart dosyasına girilmeli (KURULUM.md).',
      );
    }
    GoogleSignInAccount? account;
    try {
      account = await _googleSignIn.signIn();
    } catch (e) {
      throw BackendException('Google girişi açılamadı: $e');
    }
    if (account == null) return null;
    final auth = await account.authentication;
    if (auth.idToken == null && auth.accessToken == null) {
      throw BackendException('Google kimlik bilgisi alınamadı.');
    }
    return _profile(
      await BackendApi.instance.googleLogin(
        idToken: auth.idToken,
        accessToken: auth.accessToken,
        fullName: account.displayName,
      ),
    );
  }

  /// E-postaya 6 haneli sıfırlama kodu gönderir.
  static Future<String> sendPasswordResetEmail(String email) =>
      BackendApi.instance.requestPasswordReset(email.trim());

  /// Kod doğruysa yeni şifreyi kaydeder ve giriş yapar.
  static Future<UserProfile> resetPassword({
    required String email,
    required String code,
    required String newPassword,
  }) async => _profile(
    await BackendApi.instance.confirmPasswordReset(
      email.trim(),
      code.trim(),
      newPassword,
    ),
  );

  static Future<void> signOut() async {
    await BackendApi.instance.logout();
    if (googleConfigured) {
      try {
        await _googleSignIn.signOut();
      } catch (_) {}
    }
    SubscriptionService.instance.resetToDemo();
  }
}
