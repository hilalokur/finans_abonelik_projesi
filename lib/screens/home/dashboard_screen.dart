// ignore_for_file: unused_element
import 'package:flutter/material.dart' hide Text;

import '../../models/subscription.dart';
import '../../models/user_profile.dart';
import '../../services/app_preferences.dart';
import '../../services/currency_service.dart';
import '../../services/notification_service.dart';
import '../../services/subscription_service.dart';
import '../../services/usage_survey_service.dart';
import '../../theme/app_theme.dart';
import '../../widgets/app_background.dart';
import '../../widgets/app_components.dart';
import '../../widgets/service_brand_icon.dart';
import 'assistant_screen.dart';
import 'notifications_screen.dart';
import 'subscription_detail_screen.dart';
import '../../l10n/text.dart';
import '../../l10n/app_language.dart';

class DashboardScreen extends StatelessWidget {
  const DashboardScreen({
    super.key,
    required this.user,
    required this.onAddSubscription,
    required this.onShowSubscriptions,
  });
  final UserProfile user;
  final VoidCallback onAddSubscription;
  final VoidCallback onShowSubscriptions;

  @override
  Widget build(BuildContext context) {
    final service = SubscriptionService.instance;
    final prefs = AppPreferences.instance;
    final notifications = NotificationService.instance;
    final survey = UsageSurveyService.instance;
    survey.load();
    return AnimatedBuilder(
      animation: Listenable.merge([
        service,
        prefs,
        notifications,
        CurrencyService.instance,
        survey,
      ]),
      builder: (context, _) {
        final currency = prefs.currency;
        final monthly = service.monthlyTotalInCurrency(currency);
        final missingRates = service.hasMissingRatesFor(currency);
        final active = service.subscriptions.where((s) => s.isActive).toList()
          ..sort((a, b) => a.nextBillingDate.compareTo(b.nextBillingDate));
        return AppBackground(
          child: SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 96),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Finans Özeti',
                              style: TextStyle(
                                color: AppColors.muted,
                                fontSize: 13,
                                letterSpacing: 0.2,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 7),
                            Text(
                              'Merhaba, ${user.fullName.split(' ').first}',
                              style: const TextStyle(
                                fontSize: 24,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ],
                        ),
                      ),
                      IconButton.filledTonal(
                        tooltip: tr('Asistan'),
                        style: IconButton.styleFrom(
                          backgroundColor: AppColors.surfaceAlt,
                          foregroundColor: AppColors.primary,
                        ),
                        onPressed: () => Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => const AssistantScreen(),
                          ),
                        ),
                        icon: const Icon(
                          Icons.smart_toy_outlined,
                          color: AppColors.primary,
                        ),
                      ),
                      const SizedBox(width: 6),
                      IconButton.filledTonal(
                        tooltip: tr('Bildirimler'),
                        style: IconButton.styleFrom(
                          backgroundColor: AppColors.surfaceAlt,
                          foregroundColor: AppColors.primary,
                        ),
                        onPressed: () => Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => const NotificationsScreen(),
                          ),
                        ),
                        icon: const Icon(
                          Icons.notifications_none_rounded,
                          color: AppColors.primary,
                        ),
                      ),
                    ],
                  ),
                  if (CurrencyService.instance.rateDate != null) ...[
                    const SizedBox(height: 10),
                    Text(
                      'Referans kur${CurrencyService.instance.sourceLabel.isEmpty ? '' : ' (${CurrencyService.instance.sourceLabel})'} • ${_date(CurrencyService.instance.rateDate!)}${CurrencyService.instance.isStale ? ' • çevrimdışı önbellek' : ''}',
                      style: const TextStyle(
                        color: AppColors.muted,
                        fontSize: 11,
                      ),
                    ),
                  ],
                  if (missingRates)
                    const Padding(
                      padding: EdgeInsets.only(top: 8),
                      child: Text(
                        'Kur bulunamadı; dönüştürülmüş toplam eksik olabilir.',
                        style: TextStyle(color: AppColors.muted, fontSize: 11),
                      ),
                    ),
                  const SizedBox(height: 18),
                  _MonthlySummary(
                    monthly: monthly,
                    currency: currency,
                    ratesMissing: missingRates,
                    activeCount: active.length,
                    nextPayment: active.isEmpty ? null : active.first,
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(
                        child: _QuickAction(
                          icon: Icons.add_rounded,
                          label: 'Abonelik ekle',
                          onTap: onAddSubscription,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: _QuickAction(
                          icon: Icons.format_list_bulleted_rounded,
                          label: 'Tüm abonelikler',
                          onTap: onShowSubscriptions,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 20),
                  if (service.subscriptions.isEmpty)
                    AppEmptyState(
                      title: 'Henüz abonelik eklemedin',
                      message:
                          'İlk aboneliğini ekleyerek aylık toplamını ve yaklaşan ödemelerini gör.',
                      icon: Icons.subscriptions_outlined,
                      actionLabel: 'İlk Aboneliğini Ekle',
                      onAction: onAddSubscription,
                    )
                  else
                    _Upcoming(
                      items: active.take(3).toList(),
                      onTap: (item) => Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) =>
                              SubscriptionDetailScreen(subscription: item),
                        ),
                      ),
                      onShowAll: onShowSubscriptions,
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  String _date(DateTime d) =>
      '${d.day.toString().padLeft(2, '0')}.${d.month.toString().padLeft(2, '0')}.${d.year}';
}

class _MonthlySummary extends StatelessWidget {
  const _MonthlySummary({
    required this.monthly,
    required this.currency,
    required this.ratesMissing,
    required this.activeCount,
    required this.nextPayment,
  });
  final double monthly;
  final String currency;
  final bool ratesMissing;
  final int activeCount;
  final SubscriptionModel? nextPayment;
  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.fromLTRB(22, 22, 22, 20),
    decoration: BoxDecoration(
      gradient: const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xFF4F6791), Color(0xFF6F86A8)],
      ),
      borderRadius: BorderRadius.circular(24),
      boxShadow: [
        BoxShadow(
          color: const Color(0x214F6791),
          blurRadius: 16,
          offset: const Offset(0, 8),
        ),
      ],
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Expanded(
              child: Text(
                'Aylık abonelik tutarı',
                style: TextStyle(
                  color: Color(0xFFEAF0F8),
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: .16),
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Icon(
                Icons.account_balance_wallet_outlined,
                color: Colors.white,
                size: 20,
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          ratesMissing
              ? '— $currency'
              : '${monthly.toStringAsFixed(2)} $currency',
          style: const TextStyle(
            color: Colors.white,
            fontSize: 32,
            fontWeight: FontWeight.w900,
            letterSpacing: -.5,
          ),
        ),
        const SizedBox(height: 18),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: .12),
            borderRadius: BorderRadius.circular(16),
          ),
          child: Row(
            children: [
              Expanded(
                child: _SummaryDetail(
                  label: 'Aktif abonelik',
                  value: '$activeCount',
                ),
              ),
              Container(
                width: 1,
                height: 34,
                color: Colors.white.withValues(alpha: .18),
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(left: 14),
                  child: _SummaryDetail(
                    label: 'Yaklaşan ödeme',
                    value: nextPayment == null
                        ? 'Yok'
                        : '${nextPayment!.amount.toStringAsFixed(0)} ${nextPayment!.currency}',
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

class _SummaryDetail extends StatelessWidget {
  const _SummaryDetail({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        label,
        style: const TextStyle(color: Color(0xFFEAF0F8), fontSize: 11),
      ),
      const SizedBox(height: 4),
      Text(
        value,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 16,
          fontWeight: FontWeight.w800,
        ),
      ),
    ],
  );
}

class _QuickAction extends StatelessWidget {
  const _QuickAction({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: AppColors.surface,
    borderRadius: BorderRadius.circular(18),
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(18),
      child: Container(
        height: 68,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: const Color(0xFFE2E8F0)),
        ),
        child: Row(
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: AppColors.primary.withValues(alpha: .10),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(icon, color: AppColors.primary, size: 20),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                label,
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _Upcoming extends StatelessWidget {
  const _Upcoming({
    required this.items,
    required this.onTap,
    required this.onShowAll,
  });
  final List<SubscriptionModel> items;
  final ValueChanged<SubscriptionModel> onTap;
  final VoidCallback onShowAll;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      AppSectionHeader(
        title: 'Yaklaşan ödemeler',
        actionLabel: 'Tümünü gör',
        onAction: onShowAll,
      ),
      if (items.isEmpty)
        const AppCard(
          child: Text(
            'Yaklaşan ödeme yok.',
            style: TextStyle(color: AppColors.muted),
          ),
        )
      else
        ...items.map((item) {
          final days = item.nextBillingDate.difference(DateTime.now()).inDays;
          return AppCard(
            margin: const EdgeInsets.only(bottom: 8),
            padding: EdgeInsets.zero,
            child: ListTile(
              onTap: () => onTap(item),
              leading: ServiceBrandIcon(serviceName: item.name, size: 42),
              title: Text(item.name),
              subtitle: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '${days <= 0 ? 'Bugün' : '$days gün kaldı'} · ${item.currency} ${item.amount.toStringAsFixed(2)}',
                    style: const TextStyle(color: AppColors.muted),
                  ),
                  if (_recentChange(item) case final c?)
                    Text(
                      '${c.newAmount > c.oldAmount ? '↑' : '↓'} %${((c.newAmount - c.oldAmount).abs() / c.oldAmount * 100).toStringAsFixed(0)} ${c.newAmount > c.oldAmount ? 'zam' : 'indirim'} · ${c.oldAmount.toStringAsFixed(2)} → ${c.newAmount.toStringAsFixed(2)}',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: c.newAmount > c.oldAmount
                            ? const Color(0xFFFB923C)
                            : const Color(0xFF4ADE80),
                      ),
                    ),
                ],
              ),
              trailing: Text(
                '${item.amount.toStringAsFixed(2)} ${item.currency}',
                style: const TextStyle(
                  color: AppColors.lavender,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          );
        }),
    ],
  );
}

class _Charts extends StatelessWidget {
  const _Charts({
    required this.categories,
    required this.total,
    required this.forecast,
    required this.currency,
  });
  final Map<String, double> categories;
  final double total;
  final List<double> forecast;
  final String currency;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const AppSectionHeader(title: 'Kategori bazlı harcama'),
      AppCard(
        child: categories.isEmpty
            ? const Text(
                'Harcama verisi eklendikçe burada görünür.',
                style: TextStyle(color: AppColors.muted),
              )
            : Column(
                children: [
                  for (final entry in categories.entries)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Column(
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                entry.key,
                                style: const TextStyle(color: AppColors.muted),
                              ),
                              Text(
                                '${entry.value.toStringAsFixed(2)} $currency',
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          LinearProgressIndicator(
                            value: total <= 0 ? 0 : entry.value / total,
                            minHeight: 6,
                            backgroundColor: AppColors.surfaceAlt,
                            color: AppColors.primaryLight,
                          ),
                        ],
                      ),
                    ),
                ],
              ),
      ),
      const SizedBox(height: 14),
      const AppSectionHeader(title: 'Yaklaşan 6 ayın gideri'),
      AppCard(
        child: SizedBox(
          height: 115,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (var i = 0; i < forecast.length; i++)
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        Text(
                          forecast[i].round().toString(),
                          style: const TextStyle(
                            fontSize: 9,
                            color: AppColors.muted,
                          ),
                        ),
                        const SizedBox(height: 5),
                        Container(
                          height: forecast.reduce((a, b) => a > b ? a : b) == 0
                              ? 3
                              : 65 *
                                    forecast[i] /
                                    forecast.reduce((a, b) => a > b ? a : b),
                          decoration: BoxDecoration(
                            color: AppColors.primary,
                            borderRadius: BorderRadius.circular(6),
                          ),
                        ),
                        const SizedBox(height: 5),
                        Text(
                          _month(DateTime.now().month + i),
                          style: const TextStyle(
                            fontSize: 9,
                            color: AppColors.muted,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    ],
  );
  String _month(int month) => const [
    'Oca',
    'Şub',
    'Mar',
    'Nis',
    'May',
    'Haz',
    'Tem',
    'Ağu',
    'Eyl',
    'Eki',
    'Kas',
    'Ara',
  ][(month - 1) % 12];
}

class _Recent extends StatelessWidget {
  const _Recent({required this.items, required this.onTap});
  final List<SubscriptionModel> items;
  final ValueChanged<SubscriptionModel> onTap;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const AppSectionHeader(title: 'Son eklenen abonelikler'),
      if (items.isEmpty)
        const AppCard(child: Text('Henüz abonelik eklenmedi.'))
      else
        ...items.map(
          (item) => AppCard(
            margin: const EdgeInsets.only(bottom: 8),
            padding: EdgeInsets.zero,
            child: ListTile(
              onTap: () => onTap(item),
              leading: ServiceBrandIcon(serviceName: item.name, size: 40),
              title: Text(item.name),
              subtitle: Text(
                '${item.amount.toStringAsFixed(2)} ${item.currency} · ${item.billingCycle}',
              ),
            ),
          ),
        ),
    ],
  );
}

/// Bu ayın kullanım anketi doldurulmadıysa ana ekranda görünen hatırlatma.
class _SurveyPrompt extends StatelessWidget {
  const _SurveyPrompt({required this.count, required this.onTap});
  final int count;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
    borderRadius: BorderRadius.circular(22),
    onTap: onTap,
    child: AppCard(
      child: Row(
        children: [
          Icon(
            Icons.fact_check_outlined,
            color: AppColors.primaryLight,
            size: 30,
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Aylık kullanım anketi',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 3),
                Text(
                  '$count abonelik için bu ay ne kadar kullandığını söyle, '
                  'gereksiz olanları birlikte bulalım. 1 dakika sürer.',
                  style: const TextStyle(color: AppColors.muted, fontSize: 13),
                ),
              ],
            ),
          ),
          const Icon(Icons.chevron_right_rounded, color: AppColors.muted),
        ],
      ),
    ),
  );
}

/// Son 90 gün içindeki fiyat değişikliği (ana sayfada zam etiketi için).
SubscriptionPriceChange? _recentChange(SubscriptionModel item) {
  if (item.priceChanges.isEmpty) return null;
  final c = item.priceChanges.last;
  if (c.oldAmount <= 0 || (c.newAmount - c.oldAmount).abs() < 0.01) return null;
  return DateTime.now().difference(c.changedAt).inDays <= 90 ? c : null;
}
