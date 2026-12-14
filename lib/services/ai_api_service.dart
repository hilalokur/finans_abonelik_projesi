import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../utils/format.dart';

/// Python (FastAPI) AI servisiyle konuşur: OCR, yinelenen ödeme tespiti, tahmin.
///
/// Sunucu adresi:
/// - Web (Chrome): http://localhost:8000
/// - Android emülatörü: http://10.0.2.2:8000 (emülatörün bilgisayara erişim adresi)
/// - Gerçek telefon: `flutter run --dart-define=AI_API_URL=http://<bilgisayar-ip>:8000`
class AiApiService {
  AiApiService._();

  static final AiApiService instance = AiApiService._();

  static String get baseUrl {
    const override = String.fromEnvironment('AI_API_URL');
    if (override.isNotEmpty) return override;
    if (kIsWeb) return 'http://localhost:8000';
    if (defaultTargetPlatform == TargetPlatform.android) {
      return 'http://10.0.2.2:8000';
    }
    return 'http://localhost:8000';
  }

  static const _timeout = Duration(seconds: 90);

  Future<bool> isAvailable() async {
    try {
      final res = await http
          .get(Uri.parse('$baseUrl/ai/saglik'))
          .timeout(const Duration(seconds: 4));
      return res.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  /// Tek bir fiş / dekont / ekstre görseli.
  Future<AiOcrResult> scanImage(Uint8List bytes, String fileName) async {
    final req = http.MultipartRequest('POST', Uri.parse('$baseUrl/ai/ocr'))
      ..files.add(
        http.MultipartFile.fromBytes('file', bytes, filename: _safeName(fileName)),
      );
    final json = await _send(req);
    return AiOcrResult.fromJson(json);
  }

  /// Bağlı backend'in sürümü. Eski backend'de bu adres yoktur: 'eski' döner.
  /// Sunucuya ulaşılamazsa null.
  Future<String?> serverVersion() async {
    try {
      final res = await http
          .get(Uri.parse('$baseUrl/ai/surum'))
          .timeout(const Duration(seconds: 4));
      if (res.statusCode == 404) return 'eski';
      if (res.statusCode != 200) return null;
      final j = jsonDecode(utf8.decode(res.bodyBytes));
      return j is Map ? j['surum']?.toString() : null;
    } catch (_) {
      return null;
    }
  }

  /// Birden çok ekstre görseli: OCR + abonelik tespiti + gider tahmini.
  Future<AiStatementAnalysis> analyzeStatements(
    List<(Uint8List, String)> images, {
    int monthsAhead = 3,
  }) async {
    final req = http.MultipartRequest(
      'POST',
      Uri.parse('$baseUrl/ai/ekstre-analiz?months_ahead=$monthsAhead'),
    );
    for (final (bytes, name) in images) {
      req.files.add(
        http.MultipartFile.fromBytes('files', bytes, filename: _safeName(name)),
      );
    }
    final json = await _send(req);
    return AiStatementAnalysis.fromJson(json);
  }

  /// Daha önce okunmuş işlemleri (birden çok yüklemenin birleşimi) yeniden
  /// analiz eder: abonelik tespiti + gider tahmini. Görsel yüklemez.
  Future<AiStatementAnalysis> analyzeTransactions(
    List<Map<String, dynamic>> transactions, {
    int monthsAhead = 3,
    int imageCount = 0,
  }) async {
    final res = await http
        .post(
          Uri.parse('$baseUrl/ai/islem-analiz'),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({
            'transactions': transactions,
            'months_ahead': monthsAhead,
          }),
        )
        .timeout(_timeout);
    final body = utf8.decode(res.bodyBytes);
    if (res.statusCode != 200) {
      String message = 'Sunucu hatası (${res.statusCode}).';
      try {
        message = (jsonDecode(body) as Map<String, dynamic>)['detail'].toString();
      } catch (_) {}
      throw AiApiException(message);
    }
    final json = jsonDecode(body) as Map<String, dynamic>;
    return AiStatementAnalysis.fromJson(json, imageCount: imageCount);
  }

  Future<Map<String, dynamic>> _send(http.MultipartRequest req) async {
    final streamed = await req.send().timeout(_timeout);
    final body = await streamed.stream.bytesToString();
    if (streamed.statusCode != 200) {
      String message = 'Sunucu hatası (${streamed.statusCode}).';
      try {
        message = (jsonDecode(body) as Map<String, dynamic>)['detail'].toString();
      } catch (_) {}
      throw AiApiException(message);
    }
    return jsonDecode(body) as Map<String, dynamic>;
  }

  String _safeName(String name) => name.isEmpty ? 'gorsel.jpg' : name;
}

class AiApiException implements Exception {
  const AiApiException(this.message);
  final String message;
  @override
  String toString() => message;
}

DateTime? _date(Object? v) => v == null ? null : DateTime.tryParse(v as String);
double? _num(Object? v) => (v as num?)?.toDouble();

class AiTransaction {
  const AiTransaction({
    required this.date,
    required this.merchant,
    required this.merchantRaw,
    required this.amount,
    required this.currency,
    required this.knownSubscription,
    this.card,
    this.source,
    this.statementPeriod,
    this.displayName,
    this.tryAmount,
    this.rate,
    this.bankTryAmount,
    this.isSubscription = false,
  });
  final DateTime? date;
  final String merchant, merchantRaw, currency;

  /// Orijinal tutar (işlemin kendi para biriminde).
  final double? amount;
  final bool knownSubscription;

  /// Ekranda gösterilecek ad: yalnız "APPLE.COM/BILL" yazan satır iCloud değil
  /// "Apple Servisleri" olarak gösterilir.
  final String? displayName;

  /// TCMB kuruyla TL karşılığı. Kur bulunamadıysa null (yanlış TL gösterilmez).
  final double? tryAmount;

  /// Çevirmede kullanılan kur (1 birim = ? TL); TL işlemde 1.
  final double? rate;

  /// Bankanın aynı satırda yazdığı TL karşılığı (ör. "2,99 USD 102,45 TL").
  final double? bankTryAmount;

  /// Bu işlem tespit edilen bir aboneliğe ait mi (sunucu hesaplar).
  final bool isSubscription;

  String get name => (displayName == null || displayName!.isEmpty) ? merchant : displayName!;
  bool get isForeign => currency != 'TRY' && currency != 'TL';

  /// Ekstrenin kartı (ör. 'Garanti BBVA •••• 4821'); bulunamadıysa null.
  final String? card;

  /// İşlemin geldiği dosya adı.
  final String? source;

  /// Ekstrenin dönemi, ör. '01.11.2026 - 30.11.2026' (ekstrede yazıyorsa).
  final String? statementPeriod;

  /// Ekranda ekstreleri ayırmak için: kart (yoksa dosya) + ekstre dönemi.
  /// Aynı kartın farklı aylardaki ekstreleri ayrı kutularda görünür.
  String get groupKey =>
      '${card ?? source ?? 'ekstre'}${statementPeriod == null ? '' : '|$statementPeriod'}';

  factory AiTransaction.fromJson(Map<String, dynamic> j) => AiTransaction(
    date: _date(j['date']),
    merchant: (j['merchant'] ?? '') as String,
    merchantRaw: (j['merchant_raw'] ?? '') as String,
    amount: _num(j['amount']),
    currency: (j['currency'] ?? 'TRY') as String,
    knownSubscription: (j['known_subscription'] ?? false) as bool,
    card: j['card'] as String?,
    source: j['kaynak'] as String?,
    statementPeriod: j['donem'] as String?,
    displayName: j['gorunen_ad'] as String?,
    tryAmount: _num(j['tl_karsilik']),
    rate: _num(j['kur']),
    bankTryAmount: _num(j['bank_try_amount']),
    isSubscription: (j['abonelik_mi'] ?? j['known_subscription'] ?? false) as bool,
  );
}

class AiOcrResult {
  const AiOcrResult({
    required this.text,
    required this.transactions,
    this.service,
    this.amount,
    this.currency = 'TRY',
    this.date,
  });
  final String text;
  final List<AiTransaction> transactions;
  final String? service;
  final double? amount;
  final String currency;
  final DateTime? date;

  factory AiOcrResult.fromJson(Map<String, dynamic> j) {
    final r = (j['receipt'] ?? const {}) as Map<String, dynamic>;
    return AiOcrResult(
      text: (j['text'] ?? '') as String,
      transactions: [
        for (final t in (j['transactions'] ?? const []) as List)
          AiTransaction.fromJson(t as Map<String, dynamic>),
      ],
      service: r['service'] as String?,
      amount: _num(r['amount']),
      currency: (r['currency'] ?? 'TRY') as String,
      date: _date(r['date']),
    );
  }
}

class AiSubscriptionCandidate {
  const AiSubscriptionCandidate({
    required this.merchant,
    required this.period,
    required this.averageAmount,
    required this.lastAmount,
    required this.currency,
    required this.occurrences,
    required this.confidence,
    required this.knownSubscription,
    required this.priceChanged,
    this.active = true,
    this.lastDate,
    this.priceChangeText,
    this.priceOld,
    this.priceNew,
    this.pricePct,
    this.priceDate,
    this.singlePayment = false,
    this.newSubscription = false,
    this.card,
    this.lastAmountTry,
    this.rate,
    this.rateDate,
  });

  /// Son tutarın TCMB kuruyla TL karşılığı (kur yoksa null).
  final double? lastAmountTry;

  /// Kullanılan kur (1 birim = ? TL) ve kurun tarihi (dövizli abonelikte).
  final double? rate;
  final DateTime? rateDate;
  bool get isForeign => currency != 'TRY' && currency != 'TL';

  /// Ödemenin yapıldığı kart, ör. "Garanti BBVA •••• 1234" (bulunamadıysa null).
  final String? card;

  /// Tek ödemede bulundu (tekrar henüz görülmedi; bilinen servis eşleşmesi).
  final bool singlePayment;

  /// Birkaç aylık veride yalnızca son ayda görüldü: yeni başlamış olabilir.
  final bool newSubscription;
  final String merchant, period, currency;

  /// Son fiyat değişikliği, ör. "79.99 → 99.99 (+%25)".
  final String? priceChangeText;

  /// Zam/indirim ayrıntısı (ekstreler arasında tutar değiştiyse).
  final double? priceOld, priceNew, pricePct;
  final DateTime? priceDate;
  final double averageAmount, lastAmount, confidence;
  final int occurrences;
  final bool knownSubscription, priceChanged, active;
  final DateTime? lastDate;

  factory AiSubscriptionCandidate.fromJson(Map<String, dynamic> j) =>
      AiSubscriptionCandidate(
        merchant: j['merchant'] as String,
        period: (j['period'] ?? '') as String,
        averageAmount: _num(j['average_amount']) ?? 0,
        lastAmount: _num(j['last_amount']) ?? 0,
        currency: (j['currency'] ?? 'TRY') as String,
        occurrences: (j['occurrences'] ?? 0) as int,
        confidence: _num(j['confidence']) ?? 0,
        knownSubscription: (j['known_subscription'] ?? false) as bool,
        priceChanged: (j['price_changed'] ?? false) as bool,
        active: (j['active'] ?? true) as bool,
        lastDate: _date(j['last_date']),
        priceChangeText: _priceChange(j['price_change']),
        priceOld: j['price_change'] is Map ? _num(j['price_change']['old']) : null,
        priceNew: j['price_change'] is Map ? _num(j['price_change']['new']) : null,
        pricePct: j['price_change'] is Map ? _num(j['price_change']['pct']) : null,
        priceDate: j['price_change'] is Map ? _date(j['price_change']['date']) : null,
        singlePayment: (j['single_payment'] ?? false) as bool,
        newSubscription: (j['new_subscription'] ?? false) as bool,
        card: j['card'] as String?,
        lastAmountTry: _num(j['last_amount_tl']),
        rate: _num(j['kur']),
        rateDate: _date(j['kur_tarihi']),
      );

  static String? _priceChange(Object? v) {
    if (v is! Map) return null;
    final o = _num(v['old']), n = _num(v['new']), pct = _num(v['pct']);
    if (o == null || n == null) return null;
    final sign = (pct ?? 0) >= 0 ? '+' : '-';
    return '${formatNumber(o, decimals: 2)} → ${formatNumber(n, decimals: 2)}'
        '${pct == null ? '' : ' ($sign%${pct.abs().toStringAsFixed(0)})'}';
  }
}

class AiMonthTotal {
  const AiMonthTotal(this.month, this.total);
  final String month; // YYYY-MM
  final double total;
  factory AiMonthTotal.fromJson(Map<String, dynamic> j) =>
      AiMonthTotal(j['month'] as String, _num(j['total']) ?? 0);
}

class AiForecast {
  const AiForecast({
    required this.history,
    required this.forecast,
    required this.model,
    required this.backtest,
  });
  final List<AiMonthTotal> history, forecast;
  final String? model;
  final Map<String, dynamic> backtest;

  factory AiForecast.fromJson(Map<String, dynamic> j) => AiForecast(
    history: [
      for (final m in (j['history'] ?? const []) as List)
        AiMonthTotal.fromJson(m as Map<String, dynamic>),
    ],
    forecast: [
      for (final m in (j['forecast'] ?? const []) as List)
        AiMonthTotal.fromJson(m as Map<String, dynamic>),
    ],
    model: j['model'] as String?,
    backtest: (j['backtest'] ?? const {}) as Map<String, dynamic>,
  );

  String get modelLabel => switch (model) {
    'abonelik_bazli' => 'aktif aboneliklerin son tutarları',
    'naif' => 'naif model',
    'hareketli_ortalama' => 'hareketli ortalama',
    'holt' => 'Holt üstel düzeltme',
    'arima' => 'ARIMA',
    'prophet' => 'Prophet',
    _ => model ?? '-',
  };

  /// Seçilen modelin geriye dönük testteki ortalama mutlak yüzde hatası.
  double? get mape {
    final m = backtest[model];
    if (m is Map && m['MAPE_%'] != null) return (m['MAPE_%'] as num).toDouble();
    return null;
  }
}

/// Ekstre sonuç ekranının özet kartları (sunucu hesaplar). Tutarlar TL; dövizli
/// işlemler TCMB kuruyla çevrilmiştir. Kuru bulunamayan para birimleri TL
/// toplamına katılmaz, [unconverted] içinde kendi para biriminde listelenir.
class AiStatementSummary {
  const AiStatementSummary({
    required this.totalTry,
    required this.statementCount,
    required this.transactionCount,
    required this.subscriptionCount,
    required this.subscriptionTotalTry,
    required this.otherTotalTry,
    required this.unconverted,
    required this.byCurrency,
    required this.duplicatesRemoved,
    this.rateSource,
    this.rateDate,
    this.rates = const {},
  });
  final double totalTry, subscriptionTotalTry, otherTotalTry;
  final int statementCount, transactionCount, subscriptionCount, duplicatesRemoved;
  final Map<String, double> unconverted, byCurrency, rates;
  final String? rateSource;
  final DateTime? rateDate;

  static Map<String, double> _map(Object? v) => {
    if (v is Map)
      for (final e in v.entries)
        if (e.value is num) e.key.toString(): (e.value as num).toDouble(),
  };

  static AiStatementSummary? fromJson(Object? v) {
    if (v is! Map) return null;
    final kur = v['kur'] is Map ? v['kur'] as Map : const {};
    return AiStatementSummary(
      totalTry: _num(v['toplam_harcama_tl']) ?? 0,
      statementCount: (v['ekstre_sayisi'] as num?)?.toInt() ?? 0,
      transactionCount: (v['islem_sayisi'] as num?)?.toInt() ?? 0,
      subscriptionCount: (v['abonelik_sayisi'] as num?)?.toInt() ?? 0,
      subscriptionTotalTry: _num(v['abonelik_toplami_tl']) ?? 0,
      otherTotalTry: _num(v['diger_toplam_tl']) ?? 0,
      unconverted: _map(v['cevrilemeyen']),
      byCurrency: _map(v['para_birimi_toplamlari']),
      duplicatesRemoved: (v['mukerrer_atilan'] as num?)?.toInt() ?? 0,
      rateSource: kur['kaynak']?.toString(),
      rateDate: _date(kur['tarih']?.toString()),
      rates: {
        for (final c in const ['USD', 'EUR', 'GBP'])
          if (kur[c] is num) c: (kur[c] as num).toDouble(),
      },
    );
  }
}

/// Yüklenen bir dosyanın sonucu: okundu / işlem yok / okunamadı / aynı dosya.
class AiFileResult {
  const AiFileResult({
    required this.name,
    required this.status,
    required this.transactionCount,
    this.message,
    this.method,
    this.card,
    this.period,
    this.foreignCount = 0,
    this.uploadedAt,
  });
  final String name, status;
  final int transactionCount, foreignCount;
  final String? message, method, card, period;
  final DateTime? uploadedAt;

  bool get ok => status == 'okundu';

  factory AiFileResult.fromJson(Map j) => AiFileResult(
    name: (j['dosya'] ?? 'dosya').toString(),
    // eski backend 'durum' göndermez: hata varsa okunamadı, işlem yoksa işlem yok say
    status: (j['durum'] ??
            (j['hata'] != null
                ? 'okunamadi'
                : ((j['islem_sayisi'] ?? 0) == 0 ? 'islem_yok' : 'okundu')))
        .toString(),
    transactionCount: (j['islem_sayisi'] as num?)?.toInt() ?? 0,
    foreignCount: (j['doviz_islem_sayisi'] as num?)?.toInt() ?? 0,
    message: (j['hata'] ?? j['uyari'])?.toString(),
    method: j['yontem']?.toString(),
    card: j['kart']?.toString(),
    period: j['donem']?.toString(),
    uploadedAt: _date(j['yuklenme']?.toString()),
  );
}

class AiStatementAnalysis {
  const AiStatementAnalysis({
    this.raw = const {},
    required this.imageCount,
    required this.transactions,
    required this.subscriptions,
    required this.forecast,
  });
  final int imageCount;
  final List<AiTransaction> transactions;
  final List<AiSubscriptionCandidate> subscriptions;
  final AiForecast forecast;

  /// Sunucunun döndürdüğü JSON; cihazda saklamak ve sonraki yüklemelerle
  /// birleştirmek için tutulur.
  final Map<String, dynamic> raw;

  /// Ekstrelerin yükleme sırası (groupKey listesi); cihazda saklanır.
  List<String> get groupOrder => [
    for (final k in (raw['grup_sirasi'] ?? const []) as List)
      if (k is String) k,
  ];

  /// Yüklenen ekstrelerde bulunan kartlar.
  List<String> get cards => [
    for (final c in (raw['kartlar'] ?? const []) as List)
      if (c is String) c,
  ];

  /// Özet kartları (eski backend göndermezse null).
  AiStatementSummary? get summary => AiStatementSummary.fromJson(raw['ozet']);

  /// Bu cihazda yüklenen tüm dosyaların sonuçları (en yeni en sonda).
  List<AiFileResult> get files => [
    for (final f in (raw['dosyalar'] ?? raw['gorseller'] ?? const []) as List)
      if (f is Map) AiFileResult.fromJson(f),
  ];

  List<Map<String, dynamic>> get rawTransactions => [
    for (final t in (raw['transactions'] ?? const []) as List)
      Map<String, dynamic>.from(t as Map),
  ];

  factory AiStatementAnalysis.fromJson(
    Map<String, dynamic> j, {
    int? imageCount,
  }) =>
      AiStatementAnalysis(
        raw: j,
        imageCount:
            imageCount ?? ((j['gorseller'] ?? const []) as List).length,
        transactions: [
          for (final t in (j['transactions'] ?? const []) as List)
            AiTransaction.fromJson(t as Map<String, dynamic>),
        ],
        subscriptions: [
          for (final s in (j['subscriptions'] ?? const []) as List)
            AiSubscriptionCandidate.fromJson(s as Map<String, dynamic>),
        ],
        forecast: AiForecast.fromJson(
          (j['forecast'] ?? const {}) as Map<String, dynamic>,
        ),
      );
}
