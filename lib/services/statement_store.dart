import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'ai_api_service.dart';
import 'app_preferences.dart';

/// Ekstre analizlerini cihazda saklar: okunan işlemler birikir, yeni yüklenen
/// ekstreler öncekilerle birleştirilir ve son analiz sonucu ekrana geri gelir.
class StatementStore {
  StatementStore._();
  static final StatementStore instance = StatementStore._();

  String get _key => 'subtrack.statements.${AppPreferences.instance.userKey}';

  Future<AiStatementAnalysis?> load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key);
    if (raw == null) return null;
    try {
      final j = jsonDecode(raw) as Map<String, dynamic>;
      return AiStatementAnalysis.fromJson(
        Map<String, dynamic>.from(j['result'] as Map),
        imageCount: (j['imageCount'] as num?)?.toInt() ?? 0,
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> save(AiStatementAnalysis analysis) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _key,
      jsonEncode({
        'imageCount': analysis.imageCount,
        'result': {
          'transactions': analysis.raw['transactions'] ?? const [],
          'subscriptions': analysis.raw['subscriptions'] ?? const [],
          'forecast': analysis.raw['forecast'] ?? const {},
          'kartlar': analysis.raw['kartlar'] ?? const [],
          'grup_sirasi': analysis.raw['grup_sirasi'] ?? const [],
          'ozet': analysis.raw['ozet'],
          'dosyalar': analysis.raw['dosyalar'] ?? analysis.raw['gorseller'] ?? const [],
        },
      }),
    );
  }

  Future<void> clear() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_key);
  }
}
