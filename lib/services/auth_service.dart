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

  /// Kayıt: hesap doğrulanmamış açılır, e-postaya kod gönderilir.
  static Future<VerificationTicket> register({
    required String fullName,
    required String email,
    required String password,
  }) async => VerificationTicket.fromMap(
    await BackendApi.instance.register(fullName, email.trim(), password),
  );

  /// Doğrulama kodunu yeniden gönderir.
  static Future<VerificationTicket> resendVerificationCode(String email) async =>
      VerificationTicket.fromMap(
        await BackendApi.instance.resendVerificationCode(email.trim()),
      );

  /// Kod doğruysa hesabı etkinleştirir ve giriş yapar.
  static Future<UserProfile> verifyEmail({
    required String email,
    required String code,
  }) async => _profile(
    await BackendApi.instance.verifyEmail(email.trim(), code.trim()),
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

  /// E-posta değişikliği: mevcut şifreyle onaylanır, YENİ adrese kod gider.
  static Future<VerificationTicket> requestEmailChange({
    required String newEmail,
    required String password,
  }) async => VerificationTicket.fromMap(
    await BackendApi.instance.requestEmailChange(newEmail.trim(), password),
  );

  /// Kod doğruysa e-posta değişir. Abonelikler ve tüm kayıtlar aynı hesapta kalır.
  static Future<UserProfile> confirmEmailChange(String code) async =>
      _profile(await BackendApi.instance.confirmEmailChange(code.trim()));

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

/// Gönderilen doğrulama kodunun bilgileri (sunucudan gelir).
class VerificationTicket {
  const VerificationTicket({
    required this.email,
    required this.delivery,
    required this.validSeconds,
    required this.resendSeconds,
  });

  factory VerificationTicket.fromMap(Map<String, dynamic> m) =>
      VerificationTicket(
        email: (m['eposta'] ?? m['yeniEposta']) as String? ?? '',
        delivery: m['gonderim'] as String? ?? 'eposta',
        validSeconds: (m['gecerlilikSaniye'] as num?)?.toInt() ?? 300,
        resendSeconds: (m['tekrarSaniye'] as num?)?.toInt() ?? 60,
      );

  final String email;

  /// 'eposta' ya da (yalnızca geliştirme modunda) 'konsol'.
  final String delivery;
  final int validSeconds;
  final int resendSeconds;
}
