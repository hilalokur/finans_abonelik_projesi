import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'ai_api_service.dart';

/// Kullanıcıya gösterilecek hata (yanlış şifre, sunucu kapalı vb.).
class BackendException implements Exception {
  BackendException(this.message, {this.statusCode});
  final String message;
  final int? statusCode;
  @override
  String toString() => message;
}

/// Python (FastAPI) sunucusundaki /hesap uç noktaları: SQL Server'daki
/// kullanıcı, abonelik ve kullanım anketi verileri.
class BackendApi {
  BackendApi._();
  static final BackendApi instance = BackendApi._();

  static const _tokenKey = 'subtrack.authToken';
  static const _timeout = Duration(seconds: 12);

  String? _token;
  bool _restored = false;

  bool get isLoggedIn => _token != null;
  String get _base => '${AiApiService.baseUrl}/hesap';

  Future<void> restoreToken() async {
    if (_restored) return;
    final prefs = await SharedPreferences.getInstance();
    _token = prefs.getString(_tokenKey);
    _restored = true;
  }

  Future<void> _setToken(String? token) async {
    _token = token;
    _restored = true;
    final prefs = await SharedPreferences.getInstance();
    if (token == null) {
      await prefs.remove(_tokenKey);
    } else {
      await prefs.setString(_tokenKey, token);
    }
  }

  Map<String, String> get _headers => {
    'Content-Type': 'application/json',
    if (_token != null) 'Authorization': 'Bearer $_token',
  };

  Future<dynamic> _send(
    String method,
    String path, {
    Object? body,
  }) async {
    final uri = Uri.parse('$_base$path');
    final encoded = body == null ? null : jsonEncode(body);
    http.Response res;
    try {
      final Future<http.Response> request = switch (method) {
        'GET' => http.get(uri, headers: _headers),
        'POST' => http.post(uri, headers: _headers, body: encoded),
        'PUT' => http.put(uri, headers: _headers, body: encoded),
        'DELETE' => http.delete(uri, headers: _headers),
        _ => throw ArgumentError(method),
      };
      res = await request.timeout(_timeout);
    } on TimeoutException {
      throw BackendException(
        'Sunucu yanıt vermedi. Backend (uvicorn) çalışıyor mu?',
      );
    } catch (_) {
      throw BackendException(
        'Sunucuya bağlanılamadı ($_base). Backend klasöründe uvicorn çalışıyor mu?',
      );
    }
    final text = utf8.decode(res.bodyBytes);
    final data = text.isEmpty ? null : jsonDecode(text);
    if (res.statusCode >= 400) {
      final detail = data is Map ? data['detail'] : null;
      throw BackendException(
        detail is String ? detail : 'Sunucu hatası (${res.statusCode}).',
        statusCode: res.statusCode,
      );
    }
    return data;
  }

  // ---- Hesap ----------------------------------------------------------------

  Future<Map<String, dynamic>> register(
    String fullName,
    String email,
    String password,
  ) async {
    final data = await _send(
      'POST',
      '/kayit',
      body: {'adSoyad': fullName, 'eposta': email, 'sifre': password},
    );
    await _setToken(data['token'] as String);
    return Map<String, dynamic>.from(data['kullanici'] as Map);
  }

  Future<Map<String, dynamic>> login(String email, String password) async {
    final data = await _send(
      'POST',
      '/giris',
      body: {'eposta': email, 'sifre': password},
    );
    await _setToken(data['token'] as String);
    return Map<String, dynamic>.from(data['kullanici'] as Map);
  }

  /// Google hesabıyla giriş: Google'ın verdiği anahtar sunucuda doğrulanır,
  /// kullanıcı SQL Server'da yoksa oluşturulur.
  Future<Map<String, dynamic>> googleLogin({
    String? idToken,
    String? accessToken,
    String? fullName,
  }) async {
    final data = await _send(
      'POST',
      '/google',
      body: {
        'idToken': idToken,
        'accessToken': accessToken,
        'adSoyad': fullName,
      },
    );
    await _setToken(data['token'] as String);
    return Map<String, dynamic>.from(data['kullanici'] as Map);
  }

  /// Şifre sıfırlama kodu ister. Dönüş: 'eposta' (e-postaya gönderildi) ya da
  /// 'konsol' (sunucuda e-posta ayarlı değil; kod backend penceresinde).
  Future<String> requestPasswordReset(String email) async {
    final data = await _send(
      'POST',
      '/sifre-sifirla/iste',
      body: {'eposta': email},
    );
    return (data['gonderim'] ?? 'eposta') as String;
  }

  /// Kodu doğrulayıp yeni şifreyi kaydeder ve kullanıcıyı giriş yapmış sayar.
  Future<Map<String, dynamic>> confirmPasswordReset(
    String email,
    String code,
    String newPassword,
  ) async {
    final data = await _send(
      'POST',
      '/sifre-sifirla/onayla',
      body: {'eposta': email, 'kod': code, 'yeniSifre': newPassword},
    );
    await _setToken(data['token'] as String);
    return Map<String, dynamic>.from(data['kullanici'] as Map);
  }

  /// Kayıtlı oturum hâlâ geçerliyse kullanıcıyı döner; değilse null.
  Future<Map<String, dynamic>?> me() async {
    await restoreToken();
    if (_token == null) return null;
    try {
      final data = await _send('GET', '/ben');
      return Map<String, dynamic>.from(data['kullanici'] as Map);
    } on BackendException catch (e) {
      if (e.statusCode == 401) await _setToken(null);
      return null;
    }
  }

  Future<void> logout() => _setToken(null);

  // ---- Abonelikler ----------------------------------------------------------

  Future<List<Map<String, dynamic>>> fetchSubscriptions() async {
    final data = await _send('GET', '/abonelikler');
    return (data['abonelikler'] as List)
        .whereType<Map>()
        .map((m) => Map<String, dynamic>.from(m))
        .toList();
  }

  Future<void> saveSubscription(Map<String, dynamic> map) => _send(
    'PUT',
    '/abonelikler/${Uri.encodeComponent(map['id'] as String)}',
    body: map,
  );

  Future<void> deleteSubscription(String id) =>
      _send('DELETE', '/abonelikler/${Uri.encodeComponent(id)}');

  // ---- Kullanım anketi ------------------------------------------------------

  Future<List<Map<String, dynamic>>> fetchSurvey() async {
    final data = await _send('GET', '/anket');
    return (data['cevaplar'] as List)
        .whereType<Map>()
        .map((m) => Map<String, dynamic>.from(m))
        .toList();
  }

  Future<void> saveSurvey(List<Map<String, dynamic>> answers) =>
      _send('POST', '/anket', body: answers);
}
