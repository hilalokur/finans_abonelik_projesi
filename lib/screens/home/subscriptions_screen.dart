import 'package:flutter/material.dart' hide Text;

import '../../models/subscription.dart';
import '../../services/app_preferences.dart';
import '../../services/subscription_service.dart';
import '../../theme/app_theme.dart';
import '../../utils/format.dart';
import '../../widgets/app_background.dart';
import '../../widgets/app_components.dart';
import '../../widgets/service_brand_icon.dart';
import 'subscription_detail_screen.dart';
import '../../l10n/text.dart';
import '../../l10n/app_language.dart';
import '../../widgets/foreign_amount_note.dart';

enum _SubscriptionFilter { all, active, upcoming, cancelled }

class SubscriptionsScreen extends StatefulWidget {
  const SubscriptionsScreen({super.key});

  @override
  State<SubscriptionsScreen> createState() => _SubscriptionsScreenState();
}

class _SubscriptionsScreenState extends State<SubscriptionsScreen> {
  final service = SubscriptionService.instance;
  final _searchController = TextEditingController();
  String _query = '';
  _SubscriptionFilter _filter = _SubscriptionFilter.all;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _editAmount(SubscriptionModel item) async {
    final controller = TextEditingController(
      text: item.amount.toStringAsFixed(2),
    );
    final amount = await showDialog<double>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('${item.name} ücretini düzenle'),
        content: TextField(
          controller: controller,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(labelText: 'Tutar (${item.currency})'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Vazgeç'),
          ),
          AppGradientButton(
            width: 118,
            height: 42,
            onPressed: () {
              final value = double.tryParse(
                controller.text.trim().replaceAll(',', '.'),
              );
              if (value != null && value > 0) {
                Navigator.pop(dialogContext, value);
              }
            },
            child: const Text('Kaydet'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (amount != null) {
      service.updateSubscription(item.copyWith(amount: amount));
    }
  }

  Future<void> _delete(SubscriptionModel item) async {
    final confirmed = await showAppConfirmationDialog(
      context: context,
      title: 'Aboneliği sil?',
      message: '${item.name} listeden kaldırılacak.',
      confirmLabel: 'Sil',
    );
    if (confirmed == true) {
      service.removeSubscription(item.id);
    }
  }

  List<SubscriptionModel> _filtered(List<SubscriptionModel> source) {
    final now = DateTime.now();
    final query = _query.trim().toLowerCase();
    return source.where((item) {
      final matchesQuery =
          query.isEmpty ||
          item.name.toLowerCase().contains(query) ||
          item.service.toLowerCase().contains(query);
      final matchesFilter = switch (_filter) {
        _SubscriptionFilter.all => true,
        _SubscriptionFilter.active => item.isActive,
        _SubscriptionFilter.upcoming =>
          item.isActive &&
              !item.nextBillingDate.isBefore(now) &&
              item.nextBillingDate.difference(now).inDays <= 30,
        _SubscriptionFilter.cancelled => !item.isActive,
      };
      return matchesQuery && matchesFilter;
    }).toList()..sort((a, b) => a.nextBillingDate.compareTo(b.nextBillingDate));
  }

  @override
  Widget build(BuildContext context) => AppBackground(
    child: SafeArea(
      child: AnimatedBuilder(
        animation: Listenable.merge([
          service,
          AppPreferences.instance,
          AppLanguage.instance,
        ]),
        builder: (context, _) {
          final items = _filtered(service.subscriptions);
          final currency = AppPreferences.instance.currency;
          final missing = service.hasMissingRatesFor(currency);
          return CustomScrollView(
            slivers: [
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
                sliver: SliverList.list(
                  children: [
                    Semantics(
                      header: true,
                      child: const Text('Aboneliklerim', style: AppText.pageTitle),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${service.activeCount} ${tr('aktif abonelik')} · ${service.subscriptions.length} ${tr('toplam')}',
                      style: AppText.bodyMuted,
                    ),
                    const SizedBox(height: 16),
                    AppStatCard(
                      highlight: true,
                      icon: Icons.account_balance_wallet_rounded,
                      label: tr('Toplam aylık abonelik gideri'),
                      value: missing
                          ? '—'
                          : formatMoney(
                              service.monthlyTotalInCurrency(currency),
                              currency,
                            ),
                      subtitle: tr('Yalnızca aktif abonelikler'),
                    ),
                    const SizedBox(height: 16),
                    TextField(
                      controller: _searchController,
                      onChanged: (value) => setState(() => _query = value),
                      style: AppText.body.copyWith(fontSize: 17),
                      decoration: InputDecoration(
                        hintText: tr('Abonelik ara (ör. Netflix)'),
                        prefixIcon: const Icon(Icons.search_rounded, size: 26),
                        suffixIcon: _query.isEmpty
                            ? null
                            : IconButton(
                                tooltip: tr('Aramayı temizle'),
                                onPressed: () {
                                  _searchController.clear();
                                  setState(() => _query = '');
                                },
                                icon: const Icon(Icons.close_rounded),
                              ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: _SubscriptionFilter.values.map((filter) {
                        final selected = _filter == filter;
                        return ChoiceChip(
                          label: Text(_filterLabel(filter)),
                          selected: selected,
                          onSelected: (_) => setState(() => _filter = filter),
                          selectedColor: AppColors.primary,
                          backgroundColor: AppColors.surface,
                          side: BorderSide(
                            color: selected
                                ? AppColors.primary
                                : AppColors.border,
                          ),
                          showCheckmark: false,
                          labelStyle: TextStyle(
                            fontSize: 16,
                            color: selected
                                ? AppColors.onPrimary
                                : AppColors.text,
                            fontWeight: selected
                                ? FontWeight.w700
                                : FontWeight.w600,
                          ),
                          shape: const StadiumBorder(),
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 16),
                  ],
                ),
              ),
              if (items.isEmpty)
                SliverPadding(
                  padding: const EdgeInsets.all(20),
                  sliver: SliverToBoxAdapter(
                    child: AppEmptyState(
                      title: service.subscriptions.isEmpty
                          ? 'Henüz abonelik eklenmemiş.'
                          : 'Bu filtrede abonelik bulunamadı.',
                      message: service.subscriptions.isEmpty
                          ? 'Sağ alttaki + düğmesiyle ya da ekstre yükleyerek ekleyebilirsin.'
                          : null,
                      icon: Icons.subscriptions_outlined,
                    ),
                  ),
                )
              else
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 110),
                  sliver: SliverToBoxAdapter(
                    child: AppResponsiveGrid(
                      maxColumns: 3,
                      minItemWidth: 380,
                      children: [for (final i in items) _subscriptionCard(i)],
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    ),
  );

  ({String label, Color color, Color bg, IconData icon}) _status(
    SubscriptionModel item,
  ) {
    if (!item.isActive) {
      return (
        label: 'İptal edildi',
        color: AppColors.muted,
        bg: const Color(0xFFEDEBF2),
        icon: Icons.cancel_outlined,
      );
    }
    final days = item.nextBillingDate.difference(DateTime.now()).inDays;
    if (days >= 0 && days <= 7) {
      return (
        label: 'Ödeme yaklaşıyor',
        color: AppColors.warning,
        bg: AppColors.warningBg,
        icon: Icons.schedule_rounded,
      );
    }
    return (
      label: 'Aktif',
      color: AppColors.success,
      bg: AppColors.successBg,
      icon: Icons.check_circle_outline_rounded,
    );
  }

  /// Son 90 günde zam geldiyse tutar kırmızı görünür.
  bool _hasRecentIncrease(SubscriptionModel item) {
    if (item.priceChanges.isEmpty) return false;
    final c = item.priceChanges.last;
    return c.newAmount > c.oldAmount &&
        DateTime.now().difference(c.changedAt).inDays <= 90;
  }

  /// Son 90 gündeki fiyat değişikliği: "Zam: 349,99 TL → 449,99 TL (+%29)".
  /// Değişiklik yoksa ya da eskiyse null.
  Widget? _priceChangeLine(SubscriptionModel item) {
    if (item.priceChanges.isEmpty) return null;
    final c = item.priceChanges.last;
    if (c.newAmount == c.oldAmount ||
        DateTime.now().difference(c.changedAt).inDays > 90) {
      return null;
    }
    final up = c.newAmount > c.oldAmount;
    final pct = c.oldAmount > 0
        ? ((c.newAmount - c.oldAmount) / c.oldAmount * 100).abs()
        : null;
    final color = up ? AppColors.danger : AppColors.success;
    final text =
        '${up ? tr('Zam') : tr('İndirim')}: ${formatMoney(c.oldAmount, c.currency)} → '
        '${formatMoney(c.newAmount, c.currency)}'
        '${pct == null ? '' : ' (${up ? '+' : '-'}%${pct.round()})'}';
    return Container(
      margin: const EdgeInsets.only(top: 4, bottom: 2),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: up ? AppColors.dangerBg : AppColors.successBg,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            up ? Icons.trending_up_rounded : Icons.trending_down_rounded,
            size: 18,
            color: color,
          ),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              text,
              style: TextStyle(
                fontSize: 14.5,
                fontWeight: FontWeight.w700,
                color: color,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _subscriptionCard(SubscriptionModel item) {
    final status = _status(item);
    return AppCard(
      padding: EdgeInsets.zero,
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => SubscriptionDetailScreen(subscription: item),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 8, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ServiceBrandIcon(
                    serviceName: item.name,
                    size: 52,
                    category: item.category.label,
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          item.name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: AppText.itemName.copyWith(fontSize: 19),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${tr(item.category.label)} · ${tr(item.billingCycle)}',
                          style: AppText.caption,
                        ),
                        const SizedBox(height: 8),
                        AppStatusChip(
                          label: status.label,
                          color: status.color,
                          background: status.bg,
                          icon: status.icon,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          formatMoney(item.amount, item.currency),
                          style: AppText.amount.copyWith(
                            fontSize: 23,
                            color: _hasRecentIncrease(item)
                                ? AppColors.danger
                                : AppColors.text,
                          ),
                        ),
                        if (_priceChangeLine(item) != null) _priceChangeLine(item)!,
                        ForeignAmountNote(amount: item.amount, currency: item.currency),
                        const SizedBox(height: 2),
                        Text(
                          '${tr('Sonraki ödeme')}: ${formatLongDate(item.nextBillingDate)}',
                          style: AppText.body.copyWith(color: AppColors.text),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: tr('Ücreti düzenle'),
                    onPressed: () => _editAmount(item),
                    icon: const Icon(
                      Icons.edit_outlined,
                      color: AppColors.primary,
                    ),
                  ),
                  IconButton(
                    tooltip: tr('Sil'),
                    onPressed: () => _delete(item),
                    icon: const Icon(
                      Icons.delete_outline_rounded,
                      color: AppColors.danger,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _filterLabel(_SubscriptionFilter filter) => switch (filter) {
    _SubscriptionFilter.all => 'Tümü',
    _SubscriptionFilter.active => 'Aktif',
    _SubscriptionFilter.upcoming => 'Yakında',
    _SubscriptionFilter.cancelled => 'İptal',
  };
}
