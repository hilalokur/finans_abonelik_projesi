// ignore_for_file: curly_braces_in_flow_control_structures
import 'dart:async';
import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:http/http.dart' as http;

import 'ai_api_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../utils/format.dart';

/// Döviz kurları, "1 TL = ? yabancı para" olarak saklanır.
/// Kaynak: TCMB gösterge kurları (döviz satış), backend üzerinden alınır
/// (TCMB tarayıcıdan doğrudan çağrılamadığı için). Backend'e ulaşılamazsa
/// Avrupa Merkez Bankası referans kurları (Frankfurter) yedek olarak kullanılır.
class CurrencyService extends ChangeNotifier with WidgetsBindingObserver {
  CurrencyService._();
  static final CurrencyService instance = CurrencyService._();
  static const supportedCurrencies = ['TRY', 'USD', 'EUR', 'GBP'];
  static const _cacheKey = 'subtrack.frankfurter.rates.v2';

  final Map<String, double> _rates = {'TRY': 1};
  DateTime? _rateDate;
  DateTime? _fetchedAt;
  String _source = '';
  bool _stale = true;
  bool _loading = false;

  Map<String, double> get rates => Map.unmodifiable(_rates);
  DateTime? get rateDate => _rateDate;
  DateTime? get fetchedAt => _fetchedAt;

  /// Kurun kaynağı, ör. "TCMB".
  String get source => _source;

  /// Ekranda gösterilecek kısa kaynak adı.
  String get sourceLabel => _source.startsWith('TCMB')
      ? 'TCMB'
      : _source.isEmpty
      ? ''
      : 'ECB';
  bool get isStale => _stale;
  bool get isLoading => _loading;

  /// Backend TCMB'ye ulaşamadıysa nedeni (ör. SSL/antivirüs); yoksa null.
  String? get tcmbError => _tcmbError;
  String? _tcmbError;

  Timer? _timer;

  /// Kurları güncel tutar: 30 dakikada bir ve uygulama yeniden öne
  /// geldiğinde yenilenir (açık kalan sekmede kur eski güne takılmasın).
  void startAutoRefresh() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(minutes: 30), (_) => refreshRates());
    WidgetsBinding.instance.removeObserver(this);
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      final last = _fetchedAt;
      if (last == null || DateTime.now().difference(last) > const Duration(minutes: 10)) {
        refreshRates();
      }
    }
  }

  Future<void> loadCache() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_cacheKey);
    if (raw == null) return;
    try {
      final map = jsonDecode(raw) as Map<String, dynamic>;
      final rates = (map['rates'] as Map).map<String, double>(
        (key, value) => MapEntry(key.toString(), (value as num).toDouble()),
      );
      if (!_validRateMap(rates)) return;
      _rates
        ..clear()
        ..addAll(rates);
      _rateDate = DateTime.tryParse(map['rateDate'] as String? ?? '');
      _fetchedAt = DateTime.tryParse(map['fetchedAt'] as String? ?? '');
      _source = map['source'] as String? ?? '';
      _stale = true;
      notifyListeners();
    } catch (_) {
      // A corrupt cache is ignored; no guessed fallback conversions are used.
    }
  }

  Future<void> _store(
    Map<String, double> next,
    DateTime? date,
    String source, {
    bool stale = false,
  }) async {
    _rates
      ..clear()
      ..addAll(next);
    _rateDate = date;
    _fetchedAt = DateTime.now();
    _source = source;
    _stale = stale;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _cacheKey,
      jsonEncode({
        'rates': _rates,
        'rateDate': _rateDate?.toIso8601String(),
        'fetchedAt': _fetchedAt?.toIso8601String(),
        'source': _source,
      }),
    );
  }

  Future<void> refreshRates({http.Client? client}) async {
    if (_loading) return;
    _loading = true;
    notifyListeners();
    final requestClient = client ?? http.Client();
    // 1) TCMB kurları (backend üzerinden)
    try {
      final res = await requestClient
          .get(Uri.parse('${AiApiService.baseUrl}/ai/kurlar'))
          // backend TCMB'yi ve gerekirse yedeği denerken bekleyebilir
          .timeout(const Duration(seconds: 25));
      if (res.statusCode == 200) {
        final j = jsonDecode(utf8.decode(res.bodyBytes));
        if (j is Map) _tcmbError = j['tcmb_hatasi']?.toString();
        if (j is Map && j['USD'] is num && j['EUR'] is num && j['GBP'] is num) {
          final next = <String, double>{
            'TRY': 1,
            for (final c in ['USD', 'EUR', 'GBP']) c: 1 / (j[c] as num).toDouble(),
          };
          await _store(
            next,
            DateTime.tryParse(j['tarih']?.toString() ?? ''),
            j['kaynak']?.toString() ?? 'TCMB',
            stale: j['guncel'] == false,
          );
          if (client == null) requestClient.close();
          _loading = false;
          notifyListeners();
          return;
        }
      }
    } catch (_) {
      // backend kapalı: Avrupa Merkez Bankası kuruna geç
    }
    // 2) Yedek: Avrupa Merkez Bankası referans kurları (Frankfurter)
    _tcmbError ??= 'Backend\'e ulaşılamadı; TCMB kuru alınamadı.';
    try {
      final uri = Uri.https('api.frankfurter.dev', '/v2/rates', {
        'base': 'TRY',
        'quotes': 'USD,EUR,GBP',
      });
      final response = await requestClient
          .get(uri, headers: {'Accept': 'application/json'})
          .timeout(const Duration(seconds: 10));
      if (response.statusCode != 200)
        throw const FormatException('Rate API error');
      final rows = jsonDecode(response.body);
      if (rows is! List) throw const FormatException('Invalid rate response');
      final next = <String, double>{'TRY': 1};
      DateTime? latestDate;
      for (final row in rows.whereType<Map>()) {
        final quote = normalizeCurrency(row['quote']?.toString() ?? '');
        final rate = double.tryParse(row['rate']?.toString() ?? '');
        final date = DateTime.tryParse(row['date']?.toString() ?? '');
        if (supportedCurrencies.contains(quote) &&
            quote != 'TRY' &&
            rate != null &&
            rate > 0) {
          next[quote] = rate;
          if (date != null && (latestDate == null || date.isAfter(latestDate)))
            latestDate = date;
        }
      }
      if (!_validRateMap(next))
        throw const FormatException('Missing supported currencies');
      await _store(next, latestDate, 'Avrupa Merkez Bankası');
    } catch (_) {
      // Keep last successful cache; callers can clearly identify it as stale.
      _stale = true;
    } finally {
      if (client == null) requestClient.close();
      _loading = false;
      notifyListeners();
    }
  }

  bool _validRateMap(Map<String, double> map) =>
      supportedCurrencies.every((code) => map[code] != null && map[code]! > 0);

  static String normalizeCurrency(String value) {
    final normalized = value.trim().toUpperCase();
    return normalized == 'TL' ? 'TRY' : normalized;
  }

  /// Converts through TRY using fixed-point integer arithmetic (1e-8 rates).
  /// Returns null if either reference rate is unavailable.
  static double? convertAmount(
    double amount, {
    required String from,
    required String to,
    Map<String, double>? rates,
  }) {
    if (!amount.isFinite) return null;
    final source = normalizeCurrency(from);
    final target = normalizeCurrency(to);
    if (source == target) return amount;
    final active = rates ?? instance.rates;
    final fromRate = active[source];
    final toRate = active[target];
    if (fromRate == null || toRate == null || fromRate <= 0 || toRate <= 0)
      return null;
    final amountMicros = _scaledInteger(amount, 1000000);
    final fromRateScaled = _scaledInteger(fromRate, 100000000);
    final toRateScaled = _scaledInteger(toRate, 100000000);
    if (amountMicros == null || fromRateScaled == null || toRateScaled == null)
      return null;
    final numerator = BigInt.from(amountMicros) * BigInt.from(toRateScaled);
    final denominator = BigInt.from(fromRateScaled);
    final result = _roundDivide(numerator, denominator);
    return result.toDouble() / 1000000;
  }

  static int? _scaledInteger(double value, int scale) {
    final text = value.toStringAsFixed(8);
    final negative = text.startsWith('-');
    final parts = text.replaceFirst('-', '').split('.');
    final whole = BigInt.tryParse(parts.first);
    if (whole == null) return null;
    final fraction = (parts.length > 1 ? parts[1] : '')
        .padRight(8, '0')
        .substring(0, 8);
    final scaled = whole * BigInt.from(100000000) + BigInt.parse(fraction);
    final adjusted = scale == 1000000
        ? _roundDivide(scaled, BigInt.from(100))
        : scaled;
    final signed = negative ? -adjusted : adjusted;
    if (signed < BigInt.from(-9007199254740991) ||
        signed > BigInt.from(9007199254740991))
      return null;
    return signed.toInt();
  }

  static BigInt _roundDivide(BigInt numerator, BigInt denominator) {
    final sign = numerator.isNegative ? -BigInt.one : BigInt.one;
    final abs = numerator.abs();
    return sign * ((abs + denominator ~/ BigInt.two) ~/ denominator);
  }

  double? convert(double amount, {required String from, required String to}) =>
      convertAmount(amount, from: from, to: to, rates: _rates);

  String format(double amount, String currency) {
    final value = convert(amount, from: 'TRY', to: currency);
    return value == null
        ? '— ${normalizeCurrency(currency)}'
        : formatMoney(value, normalizeCurrency(currency));
  }
}
