import 'package:flutter/material.dart' hide Text;

import '../../models/app_notification.dart';
import '../../models/subscription.dart';
import '../../services/notification_service.dart';
import '../../services/subscription_service.dart';
import '../../theme/app_theme.dart';
import '../../widgets/app_background.dart';
import '../../widgets/app_components.dart';
import '../../widgets/service_brand_icon.dart';
import '../../services/push_notification_service.dart';
import 'subscription_detail_screen.dart';
import 'usage_survey_screen.dart';
import '../../l10n/text.dart';
import '../../l10n/app_language.dart';

class NotificationsScreen extends StatelessWidget {
  const NotificationsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final notifications = NotificationService.instance;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Bildirimler'),
        actions: [
          IconButton(
            tooltip: tr('Telefona test bildirimi gönder'),
            icon: const Icon(Icons.notifications_active_outlined),
            onPressed: () async {
              final messenger = ScaffoldMessenger.of(context);
              final sent = await PushNotificationService.instance.showNow(
                tr('Yarın ödeme var: Netflix'),
                tr('Netflix aboneliğin için yarın 149.99 TL ödenecek.'),
              );
              messenger.showSnackBar(
                SnackBar(
                  content: Text(
                    sent
                        ? 'Test bildirimi gönderildi. Telefonun bildirim alanına bak.'
                        : 'Telefon bildirimleri yalnızca Android ve iOS uygulamasında çalışır.',
                  ),
                ),
              );
            },
          ),
          TextButton(
            onPressed: notifications.markAllRead,
            child: const Text('Tümünü oku'),
          ),
        ],
      ),
      body: AppBackground(
        child: SafeArea(
          child: StatefulBuilder(
            builder: (context, setFilter) => AnimatedBuilder(
            animation: notifications,
            builder: (context, _) {
              final all = notifications.notifications;
              final items = [
                for (final n in all)
                  if (_category == 'all' || _categoryOf(n.type) == _category) n,
              ];
              final unread = all.where((n) => !n.isRead).length;
              final filters = Padding(
                padding: const EdgeInsets.fromLTRB(20, 6, 20, 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (unread > 0)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: AppStatusChip(
                          label: '$unread ${tr('okunmamış bildirim')}',
                          color: AppColors.primary,
                          background: AppColors.surfaceAlt,
                          icon: Icons.mark_email_unread_outlined,
                        ),
                      ),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final c in _categories.entries)
                          ChoiceChip(
                            label: Text(c.value),
                            selected: _category == c.key,
                            showCheckmark: false,
                            selectedColor: AppColors.primary,
                            labelStyle: TextStyle(
                              fontSize: 15.5,
                              fontWeight: FontWeight.w700,
                              color: _category == c.key
                                  ? AppColors.onPrimary
                                  : AppColors.text,
                            ),
                            onSelected: (_) =>
                                setFilter(() => _category = c.key),
                          ),
                      ],
                    ),
                  ],
                ),
              );
              if (items.isEmpty) {
                return ListView(
                  children: [
                    filters,
                    const Padding(
                      padding: EdgeInsets.all(28),
                      child: AppEmptyState(
                        icon: Icons.notifications_off_outlined,
                        title: 'Şimdilik bildirim yok',
                        message:
                            'Yeni abonelik ve ödeme hatırlatmaları burada görünecek.',
                      ),
                    ),
                  ],
                );
              }
              return ListView.builder(
                padding: const EdgeInsets.fromLTRB(0, 0, 0, 28),
                itemCount: items.length + 1,
                itemBuilder: (context, index) {
                  if (index == 0) return filters;
                  final item = items[index - 1];
                  final model = item.subscriptionId == null
                      ? null
                      : _findSubscription(item.subscriptionId!);
                  return AppCard(
                    margin: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                    padding: EdgeInsets.zero,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(22),
                      onTap: () {
                        notifications.markRead(item);
                        if (item.type == AppNotificationType.usageSurvey) {
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => const UsageSurveyScreen(),
                            ),
                          );
                        } else if (model != null) {
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) =>
                                  SubscriptionDetailScreen(subscription: model),
                            ),
                          );
                        }
                      },
                      child: Padding(
                        padding: const EdgeInsets.all(15),
                        child: Row(
                          children: [
                            if (model != null)
                              ServiceBrandIcon(
                                serviceName: model.name,
                                size: 44,
                              )
                            else
                              _notificationIcon(item.type),
                            const SizedBox(width: 13),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    item.title,
                                    style: TextStyle(
                                      fontWeight: item.isRead
                                          ? FontWeight.w500
                                          : FontWeight.w800,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    item.message,
                                    style: const TextStyle(
                                      color: AppColors.muted,
                                      fontSize: 15,
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    _dateTime(item.createdAt),
                                    style: TextStyle(
                                      color: AppColors.primaryLight,
                                      fontSize: 14,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            if (!item.isRead)
                              Padding(
                                padding: EdgeInsets.only(left: 8),
                                child: CircleAvatar(
                                  radius: 4,
                                  backgroundColor: AppColors.primaryLight,
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              );
            },
          ),
          ),
        ),
      ),
    );
  }

  /// Seçili kategori (ekran açıkken korunur).
  static String _category = 'all';

  static const _categories = <String, String>{
    'all': 'Tümü',
    'payment': 'Yaklaşan ödemeler',
    'price': 'Fiyat artışları',
    'saving': 'Tasarruf önerileri',
    'system': 'Sistem bildirimleri',
  };

  static String _categoryOf(AppNotificationType type) => switch (type) {
    AppNotificationType.renewal ||
    AppNotificationType.trial ||
    AppNotificationType.paymentCompleted => 'payment',
    AppNotificationType.priceChange => 'price',
    AppNotificationType.usageSurvey || AppNotificationType.budget => 'saving',
    AppNotificationType.subscriptionAdded => 'system',
  };

  SubscriptionModel? _findSubscription(String id) {
    for (final item in SubscriptionService.instance.subscriptions) {
      if (item.id == id) return item;
    }
    return null;
  }

  Widget _notificationIcon(AppNotificationType type) {
    final icon = switch (type) {
      AppNotificationType.renewal => Icons.alarm_rounded,
      AppNotificationType.subscriptionAdded => Icons.add_circle_outline_rounded,
      AppNotificationType.paymentCompleted =>
        Icons.check_circle_outline_rounded,
      AppNotificationType.trial => Icons.hourglass_bottom_rounded,
      AppNotificationType.priceChange => Icons.price_change_rounded,
      AppNotificationType.budget => Icons.account_balance_wallet_outlined,
      AppNotificationType.usageSurvey => Icons.fact_check_outlined,
    };
    return Container(
      width: 44,
      height: 44,
      decoration: BoxDecoration(
        color: AppColors.primary.withValues(alpha: .18),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Icon(icon, color: AppColors.primaryLight),
    );
  }

  String _dateTime(DateTime date) =>
      '${date.day.toString().padLeft(2, '0')}.${date.month.toString().padLeft(2, '0')}.${date.year} · ${date.hour.toString().padLeft(2, '0')}:${date.minute.toString().padLeft(2, '0')}';
}
