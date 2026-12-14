import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/subscription.dart';
import 'app_preferences.dart';
import 'backend_api.dart';
import 'currency_service.dart';
import 'subscription_service.dart';
import '../utils/format.dart';

/// "Bu ay ne sıklıkla kullandın?" sorusunun cevapları.
enum UsageFrequency { never, monthly1to3, weekly1to2, weekly3to5, daily }

extension UsageFrequencyInfo on UsageFrequency {
  String get label => switch (this) {
    UsageFrequency.never => 'Hiç kullanmadım',
    UsageFrequency.monthly1to3 => 'Ayda 1-3 kez',
    UsageFrequency.weekly1to2 => 'Haftada 1-2',
    UsageFrequency.weekly3to5 => 'Haftada 3-5',
    UsageFrequency.daily => 'Her gün',
  };

  /// Ay içindeki yaklaşık kullanım sayısı (kullanım başına maliyet için).
  int get usesPerMonth => switch (this) {
    UsageFrequency.never => 0,
    UsageFrequency.monthly1to3 => 2,
    UsageFrequency.weekly1to2 => 6,
    UsageFrequency.weekly3to5 => 16,
    UsageFrequency.daily => 30,
  };
}

/// "Ödediğin paraya değiyor mu?" sorusunun cevapları.
enum ValueRating { worth, unsure, notWorth }

extension ValueRatingInfo on ValueRating {
  String get label => switch (this) {
    ValueRating.worth => 'Değiyor',
    ValueRating.unsure => 'Kararsızım',
    ValueRating.notWorth => 'Değmiyor',
  };
}

@immutable
class UsageResponse {
  const UsageResponse({
    required this.subscriptionId,
    required this.month,
    required this.frequency,
    required this.value,
    required this.answeredAt,
  });
  final String subscriptionId;
  final String month; // YYYY-MM
  final UsageFrequency frequency;
  final ValueRating value;
  final DateTime answeredAt;

  Map<String, dynamic> toMap() => {
    'subscriptionId': subscriptionId,
    'month': month,
    'frequency': frequency.name,
    'value': value.name,
    'answeredAt': answeredAt.toIso8601String(),
  };

  factory UsageResponse.fromMap(Map<String, dynamic> m) => UsageResponse(
    subscriptionId: m['subscriptionId'] as String,
    month: m['month'] as String,
    frequency: UsageFrequency.values.byName(m['frequency'] as String),
    value: ValueRating.values.byName(m['value'] as String),
    answeredAt: DateTime.parse(m['answeredAt'] as String),
  );
}

enum RecommendationType { cancel, watch, downgrade, yearly, keep }

extension RecommendationTypeInfo on RecommendationType {
  String get label => switch (this) {
    RecommendationType.cancel => 'İptal etmeyi düşün',
    RecommendationType.watch => 'Takipte',
    RecommendationType.downgrade => 'Daha ucuz pakete geç',
    RecommendationType.yearly => 'Yıllık plana geç',
    RecommendationType.keep => 'Tutmaya değer',
  };
}

@immutable
class UsageRecommendation {
  const UsageRecommendation({
    required this.subscription,
    required this.type,
    required this.reason,
    required this.priority,
    this.costPerUse,
    this.yearlySaving,
    this.displayCurrency = 'TRY',
  });
  final SubscriptionModel subscription;
  final RecommendationType type;
  final String reason;
  final int priority; // 3 = en acil
  final double? costPerUse;
  final double? yearlySaving;
  final String displayCurrency;
}

/// Aylık kullanım anketi ve kullanım sıklığına dayalı tasarruf önerileri.
class UsageSurveyService extends ChangeNotifier {
  UsageSurveyService._();
  static final UsageSurveyService instance = UsageSurveyService._();

  final List<UsageResponse> _responses = [];
  String? _loadedUser;
  bool _loading = false;

  static String monthKey(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}';
  static String get currentMonth => monthKey(DateTime.now());

  String get _storageKey => 'subtrack.usage.${AppPreferences.instance.userKey}';

  Future<void> load() async {
    final user = AppPreferences.instance.userKey;
    if (_loadedUser == user || _loading) return;
    _loading = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_storageKey);
      _responses
        ..clear()
        ..addAll(
          raw == null
              ? const []
              : (jsonDecode(raw) as List).whereType<Map>().map(
                  (m) => UsageResponse.fromMap(Map<String, dynamic>.from(m)),
                ),
        );
      _loadedUser = user;
      notifyListeners();
    } finally {
      _loading = false;
    }
  }

  Future<void> _save() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _storageKey,
      jsonEncode(_responses.map((r) => r.toMap()).toList()),
    );
  }

  /// Giriş yapılmışsa SQL Server'daki cevapları alır, yereldekilerle birleştirir.
  Future<void> syncFromServer() async {
    if (!BackendApi.instance.isLoggedIn) return;
    await load();
    final remote = (await BackendApi.instance.fetchSurvey()).map(
      UsageResponse.fromMap,
    );
    for (final r in remote) {
      _responses.removeWhere(
        (x) => x.subscriptionId == r.subscriptionId && x.month == r.month,
      );
      _responses.add(r);
    }
    notifyListeners();
    await _save();
  }

  List<SubscriptionModel> get _active =>
      SubscriptionService.instance.subscriptions.where((s) => s.isActive).toList();

  UsageResponse? responseFor(String subscriptionId, String month) {
    for (final r in _responses) {
      if (r.subscriptionId == subscriptionId && r.month == month) return r;
    }
    return null;
  }

  /// Bu ay anketi henüz doldurulmamış aktif abonelikler.
  List<SubscriptionModel> get pendingThisMonth => _active
      .where((s) => responseFor(s.id, currentMonth) == null)
      .toList();

  Future<void> submit(
    Map<String, (UsageFrequency, ValueRating)> answers, {
    String? month,
  }) async {
    final m = month ?? currentMonth;
    _responses.removeWhere(
      (r) => r.month == m && answers.containsKey(r.subscriptionId),
    );
    answers.forEach((id, a) {
      _responses.add(
        UsageResponse(
          subscriptionId: id,
          month: m,
          frequency: a.$1,
          value: a.$2,
          answeredAt: DateTime.now(),
        ),
      );
    });
    notifyListeners();
    await _save();
    if (BackendApi.instance.isLoggedIn) {
      try {
        await BackendApi.instance.saveSurvey(
          _responses
              .where((r) => r.month == m && answers.containsKey(r.subscriptionId))
              .map((r) => r.toMap())
              .toList(),
        );
      } catch (e) {
        debugPrint('Anket sunucuya kaydedilemedi: $e');
      }
    }
  }

  /// Bir aboneliğin en yeni cevaptan eskiye doğru son [n] ayı.
  List<UsageResponse> history(String subscriptionId, {int n = 3}) {
    final list = _responses.where((r) => r.subscriptionId == subscriptionId).toList()
      ..sort((a, b) => b.month.compareTo(a.month));
    return list.take(n).toList();
  }

  List<UsageRecommendation> recommendations() {
    final currency = AppPreferences.instance.currency;
    final result = <UsageRecommendation>[];
    for (final s in _active) {
      final h = history(s.id);
      if (h.isEmpty) continue;
      final monthly = SubscriptionService.instance.monthlyEquivalent(s);
      final monthlyDisplay =
          CurrencyService.instance.convert(monthly, from: s.currency, to: currency) ??
          monthly;
      final r0 = h[0];
      // Son cevap 2 aydan eskiyse öneri verme: kullanım değişmiş olabilir.
      if (_monthsBetween(r0.month, currentMonth) > 1) continue;
      // Önceki cevaplar ancak ardışık aylara aitse "iki aydır" denebilir.
      final r1 = h.length > 1 && _monthsBetween(h[1].month, r0.month) == 1 ? h[1] : null;
      final r2 = r1 != null && h.length > 2 && _monthsBetween(h[2].month, r1.month) == 1
          ? h[2]
          : null;
      // "Kullanım başına pahalı" eşiği 75 TL; görüntüleme para birimine çevrilir.
      final expensivePerUse =
          CurrencyService.instance.convert(75, from: 'TRY', to: currency) ?? 75;
      final uses = r0.frequency.usesPerMonth;
      final costPerUse = uses == 0 ? null : monthlyDisplay / uses;
      final isMonthly = !s.billingCycle.toLowerCase().contains('yıl');

      RecommendationType type;
      String reason;
      int priority;
      if (uses == 0 && r1 != null && r1.frequency == UsageFrequency.never) {
        type = RecommendationType.cancel;
        priority = 3;
        reason = 'İki aydır hiç kullanmadın.';
      } else if (r0.value == ValueRating.notWorth && uses <= 2) {
        type = RecommendationType.cancel;
        priority = 3;
        reason = 'Az kullanıyorsun ve ödediğin paraya değmediğini düşünüyorsun.';
      } else if (uses == 0) {
        type = RecommendationType.watch;
        priority = 2;
        reason = 'Bu ay hiç kullanmadın. Gelecek ay da kullanmazsan iptal etmeyi düşün.';
      } else if (uses <= 2 && costPerUse != null && costPerUse >= expensivePerUse) {
        type = RecommendationType.downgrade;
        priority = 2;
        reason =
            'Kullanım başına yaklaşık ${formatMoney(costPerUse, currency, decimals: 0)} ödüyorsun. '
            'Daha ucuz bir paket ya da paylaşımlı plan işini görebilir.';
      } else if (r2 != null &&
          r2.frequency.usesPerMonth >= 6 &&
          uses * 2 <= r2.frequency.usesPerMonth) {
        type = RecommendationType.watch;
        priority = 1;
        reason = 'Son üç ayda kullanımın yarıdan fazla azaldı.';
      } else if (isMonthly &&
          uses >= 16 &&
          r1 != null &&
          r1.frequency.usesPerMonth >= 16 &&
          r0.value == ValueRating.worth) {
        type = RecommendationType.yearly;
        priority = 1;
        reason =
            'Düzenli ve sık kullanıyorsun. Yıllık plan çoğu serviste aylığa göre daha ucuzdur; fiyatını karşılaştır.';
      } else {
        type = RecommendationType.keep;
        priority = 0;
        reason = 'Kullanımın ödediğin ücretle uyumlu görünüyor.';
      }
      result.add(
        UsageRecommendation(
          subscription: s,
          type: type,
          reason: reason,
          priority: priority,
          costPerUse: costPerUse,
          yearlySaving: type == RecommendationType.cancel ? monthlyDisplay * 12 : null,
          displayCurrency: currency,
        ),
      );
    }
    result.sort((a, b) => b.priority.compareTo(a.priority));
    return result;
  }

  /// 'YYYY-MM' biçimindeki iki ay arasındaki fark (b - a).
  static int _monthsBetween(String a, String b) {
    final ay = int.parse(a.substring(0, 4)), am = int.parse(a.substring(5, 7));
    final by = int.parse(b.substring(0, 4)), bm = int.parse(b.substring(5, 7));
    return (by - ay) * 12 + (bm - am);
  }

  /// İptal önerilen aboneliklerin toplam yıllık tasarrufu (görüntüleme para biriminde).
  double potentialYearlySaving(List<UsageRecommendation> recs) =>
      recs.fold(0, (sum, r) => sum + (r.yearlySaving ?? 0));
}
