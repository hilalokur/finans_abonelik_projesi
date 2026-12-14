import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import '../l10n/app_language.dart';
import '../models/subscription.dart';
import 'subscription_service.dart';
import '../utils/format.dart';

/// Telefona (Android/iOS) bildirim gönderir. Uygulama kapalıyken de çalışır:
/// - ödeme gününden 1 gün önce ve ödeme günü sabahı,
/// - ücretsiz deneme bitmeden 2 gün önce,
/// - her ayın 1'inde kullanım anketi hatırlatması.
/// Bildirimler telefonun kendisinde zamanlanır; sunucu veya internet gerekmez.
/// Web'de telefon bildirimi olmadığı için bu servis hiçbir şey yapmaz.
class PushNotificationService {
  PushNotificationService._();
  static final PushNotificationService instance = PushNotificationService._();

  // Web'de hiç oluşturulmasın diye ilk kullanımda oluşturulur.
  late final _plugin = FlutterLocalNotificationsPlugin();
  bool _ready = false;
  Timer? _debounce;

  bool get isSupported =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  static const _details = NotificationDetails(
    android: AndroidNotificationDetails(
      'odeme_hatirlatmalari',
      'Ödeme hatırlatmaları',
      channelDescription: 'Yaklaşan abonelik ödemeleri ve deneme süresi bitişleri',
      importance: Importance.high,
      priority: Priority.high,
    ),
    iOS: DarwinNotificationDetails(),
  );

  /// Giriş yapıldıktan sonra bir kez çağrılır: izin ister, bildirimleri kurar.
  Future<void> init() async {
    if (!isSupported || _ready) return;
    tzdata.initializeTimeZones();
    await _plugin.initialize(
      const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
        iOS: DarwinInitializationSettings(
          requestAlertPermission: false,
          requestBadgePermission: false,
          requestSoundPermission: false,
        ),
      ),
    );
    await _plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >()
        ?.requestNotificationsPermission();
    await _plugin
        .resolvePlatformSpecificImplementation<
          IOSFlutterLocalNotificationsPlugin
        >()
        ?.requestPermissions(alert: true, badge: true, sound: true);
    _ready = true;
    SubscriptionService.instance.addListener(_scheduleSoon);
    AppLanguage.instance.addListener(_scheduleSoon); // dil değişince metinleri yenile
    await rescheduleAll();
  }

  void _scheduleSoon() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(seconds: 1), rescheduleAll);
  }

  /// Hemen bir bildirim gösterir (ör. "Test bildirimi").
  Future<bool> showNow(String title, String body) async {
    if (!isSupported) return false;
    await init();
    await _plugin.show(
      DateTime.now().millisecondsSinceEpoch ~/ 1000 % 100000,
      title,
      body,
      _details,
    );
    return true;
  }

  /// Tüm planlı bildirimleri abonelik listesine göre yeniden kurar.
  Future<void> rescheduleAll() async {
    if (!_ready) return;
    await _plugin.cancelAll();
    // Misafir modundaki örnek abonelikler için gerçek hatırlatma kurulmaz.
    if (!SubscriptionService.instance.isSyncedWithServer) return;
    final now = DateTime.now();
    final horizon = now.add(const Duration(days: 60));
    final subs = SubscriptionService.instance.subscriptions.where(
      (s) => s.isActive,
    );
    for (final s in subs) {
      final d = s.nextBillingDate;
      final amount = formatMoney(s.amount, _currency(s));
      final en = AppLanguage.instance.isEnglish;
      await _schedule(
        _id(s, 1),
        en ? 'Payment due tomorrow: ${s.name}' : 'Yarın ödeme var: ${s.name}',
        en
            ? 'Your ${s.name} subscription will be charged $amount tomorrow.'
            : '${s.name} aboneliğin için yarın $amount ödenecek.',
        DateTime(d.year, d.month, d.day - 1, 10),
        now,
        horizon,
      );
      await _schedule(
        _id(s, 2),
        en ? 'Payment day: ${s.name}' : 'Bugün ödeme günü: ${s.name}',
        en
            ? '$amount will be charged to your card. Consider cancelling if you don\'t use it.'
            : '$amount kartından çekilecek. Kullanmıyorsan iptal etmeyi düşün.',
        DateTime(d.year, d.month, d.day, 9),
        now,
        horizon,
      );
      final trial = s.trialEndDate;
      if (trial != null) {
        await _schedule(
          _id(s, 3),
          en ? 'Free trial ending: ${s.name}' : 'Deneme süresi bitiyor: ${s.name}',
          en
              ? 'It becomes a paid membership in 2 days. Cancel now if you don\'t want it.'
              : '2 gün sonra ücretli üyeliğe geçecek. İstemiyorsan şimdi iptal et.',
          DateTime(trial.year, trial.month, trial.day - 2, 10),
          now,
          horizon,
        );
      }
    }
    await _schedule(
      9000000, // 4'e bölünür: abonelik kimlikleriyle (1-3 kalanlı) çakışmaz
      tr('Aylık kullanım anketi'),
      AppLanguage.instance.isEnglish
          ? 'How much did you use each subscription this month? Take the 1-minute survey to see savings tips.'
          : 'Bu ay hangi aboneliği ne kadar kullandın? 1 dakikalık anketle tasarruf önerilerini gör.',
      DateTime(now.year, now.month + 1, 1, 10),
      now,
      horizon,
    );
  }

  Future<void> _schedule(
    int id,
    String title,
    String body,
    DateTime at,
    DateTime now,
    DateTime horizon,
  ) async {
    if (!at.isAfter(now) || at.isAfter(horizon)) return;
    await _plugin.zonedSchedule(
      id,
      title,
      body,
      tz.TZDateTime.from(at, tz.UTC),
      _details,
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
    );
  }

  int _id(SubscriptionModel s, int kind) =>
      (s.id.hashCode & 0x0FFFFFF) * 4 + kind;

  String _currency(SubscriptionModel s) =>
      s.currency == 'TRY' ? 'TL' : s.currency;
}
