import 'package:flutter/material.dart' hide Text;

import '../../models/subscription.dart';
import '../../models/user_profile.dart';
import '../../services/app_preferences.dart';
import '../../services/currency_service.dart';
import '../../services/notification_service.dart';
import '../../services/subscription_service.dart';
import '../../services/usage_survey_service.dart';
import '../../theme/app_theme.dart';
import '../../utils/format.dart';
import '../../widgets/app_background.dart';
import '../../widgets/app_components.dart';
import '../../widgets/service_brand_icon.dart';
import 'ai_statement_screen.dart';
import 'assistant_screen.dart';
import 'notifications_screen.dart';
import 'subscription_detail_screen.dart';
import 'usage_survey_screen.dart';
import '../../l10n/text.dart';
import '../../l10n/app_language.dart';

/// Ana sayfa: finansal özet kartları, hızlı işlemler (Ekstre Yükle öne çıkarılmış),
/// yaklaşan ödemeler ve aktif abonelikler. Tüm tutarlar gerçek abonelik verisinden gelir.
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
    final survey = UsageSurveyService.instance;
    survey.load();
    return AnimatedBuilder(
      animation: Listenable.merge([
        service,
        prefs,
        NotificationService.instance,
        CurrencyService.instance,
        survey,
        AppLanguage.instance,
      ]),
      builder: (context, _) {
        final currency = prefs.currency;
        final monthly = service.monthlyTotalInCurrency(currency);
        final missingRates = service.hasMissingRatesFor(currency);
        final active = service.subscriptions.where((s) => s.isActive).toList()
          ..sort((a, b) => a.nextBillingDate.compareTo(b.nextBillingDate));
        final now = DateTime.now();
        final next30 = active
            .where(
              (s) =>
                  !s.nextBillingDate.isBefore(
                    DateTime(now.year, now.month, now.day),
                  ) &&
                  s.nextBillingDate.difference(now).inDays <= 30,
            )
            .toList();
        final firstName = user.fullName.trim().isEmpty
            ? ''
            : user.fullName.trim().split(' ').first;
        void open(Widget page) =>
            Navigator.push(context, MaterialPageRoute(builder: (_) => page));

        final stats = <Widget>[
          if (prefs.dashboardIsVisible('monthly'))
            AppStatCard(
              highlight: true,
              icon: Icons.account_balance_wallet_rounded,
              label: tr('Aylık toplam abonelik gideri'),
              value: missingRates ? '—' : formatMoney(monthly, currency),
              subtitle: tr('Aktif aboneliklerin aylık karşılığı'),
            ),
          if (prefs.dashboardIsVisible('yearly'))
            AppStatCard(
              icon: Icons.calendar_month_rounded,
              label: tr('Yıllık tahmini gider'),
              value: missingRates ? '—' : formatMoney(monthly * 12, currency),
              subtitle: tr('Bugünkü fiyatlarla 12 ay'),
            ),
          if (prefs.dashboardIsVisible('active'))
            AppStatCard(
              icon: Icons.subscriptions_rounded,
              label: tr('Aktif abonelik'),
              value: '${service.activeCount}',
              subtitle: tr('Tümünü görmek için dokun'),
              onTap: onShowSubscriptions,
            ),
          if (prefs.dashboardIsVisible('upcoming'))
            AppStatCard(
              icon: Icons.event_available_rounded,
              label: tr('Yaklaşan ödemeler (30 gün)'),
              value: '${next30.length}',
              subtitle: next30.isEmpty
                  ? tr('30 gün içinde ödeme yok')
                  : '${next30.first.name} · ${daysLeftLabel(next30.first.nextBillingDate)}',
            ),
        ];

        return AppBackground(
          child: SafeArea(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
              children: [
                // --- Karşılama ---
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Semantics(
                            header: true,
                            child: Text(
                              firstName.isEmpty
                                  ? 'Merhaba 👋'
                                  : '${tr('Merhaba')}, $firstName 👋',
                              style: AppText.pageTitle,
                            ),
                          ),
                          const SizedBox(height: 4),
                          const Text(
                            'Aboneliklerinin ve düzenli giderlerinin özeti',
                            style: AppText.bodyMuted,
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: tr('Bildirimler'),
                      onPressed: () => open(const NotificationsScreen()),
                      style: IconButton.styleFrom(
                        backgroundColor: AppColors.surface,
                        side: const BorderSide(color: AppColors.border),
                        minimumSize: const Size(52, 52),
                      ),
                      icon: const Icon(
                        Icons.notifications_none_rounded,
                        color: AppColors.text,
                        size: 28,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 20),
                // --- Finansal özet kartları ---
                if (stats.isNotEmpty)
                  AppResponsiveGrid(
                    maxColumns: 4,
                    minItemWidth: 250,
                    children: stats,
                  ),
                if (missingRates)
                  const Padding(
                    padding: EdgeInsets.only(top: 10),
                    child: Text(
                      'Kur bulunamadı; dönüştürülmüş toplam eksik olabilir.',
                      style: TextStyle(
                        color: AppColors.danger,
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                const SizedBox(height: 26),
                // --- Hızlı işlemler (kaydırmadan erişilebilir) ---
                const AppSectionHeader(title: 'Hızlı İşlemler'),
                const SizedBox(height: 12),
                AppResponsiveGrid(
                  maxColumns: 4,
                  minItemWidth: 160,
                  spacing: 12,
                  children: [
                    // Ekstre yükleme; tek fiş/fatura okuma "Abonelik Ekle" içinde
                    _QuickAction(
                      icon: Icons.upload_file_rounded,
                      label: 'Ekstre Yükle ve Analiz Et',
                      onTap: () => open(const AiStatementScreen()),
                    ),
                    _QuickAction(
                      icon: Icons.add_circle_outline_rounded,
                      label: 'Abonelik Ekle',
                      onTap: onAddSubscription,
                    ),
                    _QuickAction(
                      icon: Icons.smart_toy_outlined,
                      label: 'Finans Asistanı',
                      onTap: () => open(const AssistantScreen()),
                    ),
                    _QuickAction(
                      icon: Icons.fact_check_outlined,
                      label: 'Kullanım Anketi ve Tasarruf Önerileri',
                      badge: survey.pendingThisMonth.isEmpty
                          ? null
                          : '${survey.pendingThisMonth.length}',
                      onTap: () => open(
                        UsageSurveyScreen(
                          showResultsFirst: survey.pendingThisMonth.isEmpty,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 26),
                // --- Yaklaşan ödemeler + aktif abonelikler ---
                AppResponsiveGrid(
                  maxColumns: 2,
                  minItemWidth: 440,
                  spacing: 16,
                  children: [
                    if (prefs.dashboardIsVisible('upcoming'))
                      _Upcoming(
                        items: active.take(4).toList(),
                        onTap: (item) =>
                            open(SubscriptionDetailScreen(subscription: item)),
                        onShowAll: onShowSubscriptions,
                      ),
                    if (prefs.dashboardIsVisible('recent'))
                      _ActiveList(
                        items: active,
                        currency: currency,
                        onTap: (item) =>
                            open(SubscriptionDetailScreen(subscription: item)),
                        onShowAll: onShowSubscriptions,
                      ),
                  ],
                ),
                if (CurrencyService.instance.rateDate != null) ...[
                  const SizedBox(height: 18),
                  Text(
                    '${tr('Döviz kuru kaynağı')}: ${CurrencyService.instance.sourceLabel.isEmpty ? 'TCMB' : CurrencyService.instance.sourceLabel} · ${tr('Son güncelleme')}: ${formatLongDate(CurrencyService.instance.rateDate!)}${CurrencyService.instance.isStale ? ' · ${tr('çevrimdışı önbellek')}' : ''}',
                    style: AppText.caption,
                  ),
                  if (CurrencyService.instance.sourceLabel != 'TCMB' &&
                      CurrencyService.instance.tcmbError != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(
                        '${tr('TCMB kuru alınamadı, yedek kaynak kullanılıyor')}: ${CurrencyService.instance.tcmbError}',
                        style: AppText.caption.copyWith(color: AppColors.warning),
                      ),
                    ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Uygulamanın en önemli özelliği: büyük ve belirgin "Ekstre Yükle ve Analiz Et" kartı.
class _QuickAction extends StatelessWidget {
  const _QuickAction({
    required this.icon,
    required this.label,
    required this.onTap,
    this.badge,
  });
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final String? badge;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: tr(label),
    child: Material(
      color: AppColors.surface,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 120),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: AppColors.border),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Badge(
                isLabelVisible: badge != null,
                label: badge == null ? null : Text(badge!),
                backgroundColor: AppColors.danger,
                child: Container(
                  width: 52,
                  height: 52,
                  decoration: BoxDecoration(
                    color: AppColors.surfaceAlt,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Icon(icon, color: AppColors.primary, size: 30),
                ),
              ),
              const SizedBox(height: 10),
              Text(
                label,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: AppColors.text,
                ),
              ),
            ],
          ),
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
  Widget build(BuildContext context) => AppCard(
    padding: const EdgeInsets.fromLTRB(18, 14, 18, 8),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _CardHeader(
          title: 'Yaklaşan Ödemeler',
          action: 'Tümünü gör',
          onAction: onShowAll,
        ),
        if (items.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 14),
            child: Text('Yaklaşan ödeme yok.', style: AppText.bodyMuted),
          )
        else
          for (var i = 0; i < items.length; i++) ...[
            if (i > 0) const Divider(height: 1),
            _PaymentRow(
              item: items[i],
              onTap: () => onTap(items[i]),
              subtitle:
                  '${formatLongDate(items[i].nextBillingDate)} · ${daysLeftLabel(items[i].nextBillingDate)}',
              amount: formatMoney(items[i].amount, items[i].currency),
            ),
          ],
      ],
    ),
  );
}

class _ActiveList extends StatelessWidget {
  const _ActiveList({
    required this.items,
    required this.currency,
    required this.onTap,
    required this.onShowAll,
  });
  final List<SubscriptionModel> items;
  final String currency;
  final ValueChanged<SubscriptionModel> onTap;
  final VoidCallback onShowAll;

  @override
  Widget build(BuildContext context) {
    final service = SubscriptionService.instance;
    final shown = items.take(4).toList();
    return AppCard(
      padding: const EdgeInsets.fromLTRB(18, 14, 18, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _CardHeader(
            title: 'Aktif Abonelikler',
            action: 'Tüm Abonelikleri Gör',
            onAction: onShowAll,
          ),
          if (shown.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 14),
              child: Text(
                'Henüz aktif abonelik yok.',
                style: AppText.bodyMuted,
              ),
            )
          else
            for (var i = 0; i < shown.length; i++) ...[
              if (i > 0) const Divider(height: 1),
              _PaymentRow(
                item: shown[i],
                onTap: () => onTap(shown[i]),
                subtitle: '${tr(shown[i].category.label)} · ${tr('aylık karşılık')}',
                amount: formatMoney(
                  CurrencyService.convertAmount(
                        service.monthlyEquivalent(shown[i]),
                        from: shown[i].currency,
                        to: currency,
                        rates: CurrencyService.instance.rates,
                      ) ??
                      service.monthlyEquivalent(shown[i]),
                  CurrencyService.convertAmount(
                            1,
                            from: shown[i].currency,
                            to: currency,
                            rates: CurrencyService.instance.rates,
                          ) ==
                          null
                      ? shown[i].currency
                      : currency,
                ),
              ),
            ],
          if (items.length > shown.length)
            Padding(
              padding: const EdgeInsets.only(top: 4, bottom: 6),
              child: Text(
                '+${items.length - shown.length} ${tr('abonelik daha')}',
                style: AppText.caption,
              ),
            ),
        ],
      ),
    );
  }
}

class _CardHeader extends StatelessWidget {
  const _CardHeader({
    required this.title,
    required this.action,
    required this.onAction,
  });
  final String title;
  final String action;
  final VoidCallback onAction;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: Semantics(
          header: true,
          child: Text(title, style: AppText.cardTitle.copyWith(fontSize: 20)),
        ),
      ),
      TextButton(onPressed: onAction, child: Text(action)),
    ],
  );
}

/// Logo + ad + alt bilgi + büyük tutar satırı.
class _PaymentRow extends StatelessWidget {
  const _PaymentRow({
    required this.item,
    required this.onTap,
    required this.subtitle,
    required this.amount,
  });
  final SubscriptionModel item;
  final VoidCallback onTap;
  final String subtitle;
  final String amount;

  @override
  Widget build(BuildContext context) {
    final change = _recentChange(item);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Row(
          children: [
            ServiceBrandIcon(
              serviceName: item.name,
              size: 48,
              category: item.category.label,
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(item.name, style: AppText.itemName),
                  const SizedBox(height: 2),
                  Text(subtitle, style: AppText.caption),
                  if (change != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: AppStatusChip(
                        label:
                            '${change.newAmount > change.oldAmount ? tr('Zam') : tr('İndirim')} %${((change.newAmount - change.oldAmount).abs() / change.oldAmount * 100).toStringAsFixed(0)}',
                        color: change.newAmount > change.oldAmount
                            ? AppColors.danger
                            : AppColors.success,
                        background: change.newAmount > change.oldAmount
                            ? AppColors.dangerBg
                            : AppColors.successBg,
                        icon: change.newAmount > change.oldAmount
                            ? Icons.trending_up_rounded
                            : Icons.trending_down_rounded,
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            Text(
              amount,
              style: AppText.amount.copyWith(fontSize: 20),
            ),
          ],
        ),
      ),
    );
  }
}

/// Son 90 gün içindeki fiyat değişikliği (zam/indirim etiketi için).
SubscriptionPriceChange? _recentChange(SubscriptionModel item) {
  if (item.priceChanges.isEmpty) return null;
  final c = item.priceChanges.last;
  if (c.oldAmount <= 0 || (c.newAmount - c.oldAmount).abs() < 0.01) return null;
  return DateTime.now().difference(c.changedAt).inDays <= 90 ? c : null;
}
