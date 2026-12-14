import 'dart:math' as math;

import 'package:flutter/material.dart' hide Text;

import '../../models/subscription.dart';
import '../../services/app_preferences.dart';
import '../../services/currency_service.dart';
import '../../services/payment_record_service.dart';
import '../../services/report_export_service.dart';
import '../../services/subscription_service.dart';
import '../../theme/app_theme.dart';
import '../../utils/format.dart';
import '../../widgets/app_background.dart';
import '../../widgets/app_components.dart';
import '../../widgets/service_brand_icon.dart';
import '../../l10n/text.dart';
import '../../l10n/app_language.dart';

enum _AnalysisPeriod { monthly, yearly }

/// Finansal raporlama paneli. Tüm değerler kullanıcının gerçek abonelik ve
/// ödeme kayıtlarından hesaplanır; tasarım için uydurma değer kullanılmaz.
class AnalysisScreen extends StatefulWidget {
  const AnalysisScreen({super.key});

  @override
  State<AnalysisScreen> createState() => _AnalysisScreenState();
}

class _AnalysisScreenState extends State<AnalysisScreen> {
  _AnalysisPeriod _period = _AnalysisPeriod.monthly;
  final _service = SubscriptionService.instance;
  final _preferences = AppPreferences.instance;
  final _paymentRecords = PaymentRecordService.instance;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: Listenable.merge([
      _service,
      _preferences,
      _paymentRecords,
      CurrencyService.instance, // kur gelince dövizli abonelikler TL'ye çevrilip yenilenir
      AppLanguage.instance,
    ]),
    builder: (context, _) {
      final currency = _preferences.currency;
      final ratesMissing = _service.hasMissingRatesFor(currency);
      final yearlyMode = _period == _AnalysisPeriod.yearly;
      final factor = yearlyMode ? 12.0 : 1.0;
      final items = _service.subscriptions.where((i) => i.isActive).toList();
      final monthly = _service.monthlyTotalInCurrency(currency);
      final yearly = monthly * 12;
      final total = monthly * factor;
      final categories = _service
          .categoryBreakdownInCurrency(currency)
          .map((k, v) => MapEntry(k, v * factor));
      final categoryTotal = categories.values.fold<double>(0, (a, b) => a + b);
      final ranked = [...items]
        ..sort(
          (a, b) =>
              _monthlyCost(b, currency).compareTo(_monthlyCost(a, currency)),
        );
      final expensive = ranked.isEmpty ? null : ranked.first;

      // Grafik: son 3 ayın KAYITLI ödemeleri + bu ay ve sonraki 5 ayın projeksiyonu.
      final now = DateTime.now();
      final bars = <_Bar>[
        for (var i = 3; i >= 1; i--)
          _Bar(
            month: DateTime(now.year, now.month - i),
            value: _paymentRecords.totalForPeriod(
              DateTime(now.year, now.month - i),
              DateTime(now.year, now.month - i + 1),
              currency,
            ),
            projected: false,
          ),
        for (var i = 0; i < 6; i++)
          _Bar(
            month: DateTime(now.year, now.month + i),
            value: _service.projectedTotalInMonth(
              DateTime(now.year, now.month + i),
              currency,
            ),
            projected: true,
          ),
      ];
      final previous = yearlyMode
          ? _paymentRecords.totalForPeriod(
              DateTime(now.year - 1),
              DateTime(now.year),
              currency,
            )
          : _paymentRecords.totalForPeriod(
              DateTime(now.year, now.month - 1),
              DateTime(now.year, now.month),
              currency,
            );
      final savings = _service.cancelledMonthlySavingsEstimateInCurrency(
        currency,
      );
      String money(double v) => ratesMissing ? '—' : formatMoney(v, currency);

      return AppBackground(
        child: SafeArea(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
            children: [
              Row(
                children: [
                  Expanded(
                    child: Semantics(
                      header: true,
                      child: const Text('Analiz', style: AppText.pageTitle),
                    ),
                  ),
                  PopupMenuButton<String>(
                    tooltip: tr('Raporu dışa aktar'),
                    icon: const Icon(Icons.ios_share_rounded, size: 28),
                    onSelected: (format) => _export(format, currency),
                    itemBuilder: (_) => const [
                      PopupMenuItem(
                        value: 'csv',
                        child: Text('CSV dışa aktar'),
                      ),
                      PopupMenuItem(
                        value: 'pdf',
                        child: Text('PDF dışa aktar'),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 4),
              const Text(
                'Aktif aboneliklerinin harcama raporu',
                style: AppText.bodyMuted,
              ),
              const SizedBox(height: 16),
              _PeriodSelector(
                labels: const ['Aylık', 'Yıllık'],
                selectedIndex: _period.index,
                onSelected: (i) =>
                    setState(() => _period = _AnalysisPeriod.values[i]),
              ),
              if (ratesMissing) ...[
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: AppColors.warningBg,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: AppColors.warning),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(Icons.currency_exchange_rounded, color: AppColors.warning),
                      const SizedBox(width: 10),
                      const Expanded(
                        child: Text(
                          'Döviz kuru alınamadı. Dövizli abonelikler yanlış hesaplanmasın diye toplamlar gösterilmiyor; kur alınınca otomatik yenilenir.',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                            color: AppColors.warning,
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: tr('Tekrar dene'),
                        onPressed: () => CurrencyService.instance.refreshRates(),
                        icon: const Icon(Icons.refresh_rounded, color: AppColors.warning),
                      ),
                    ],
                  ),
                ),
              ] else if (items.any((i) => CurrencyService.normalizeCurrency(i.currency) != CurrencyService.normalizeCurrency(currency))) ...[
                const SizedBox(height: 10),
                Text(
                  '${tr('Dövizli abonelikler')} ${CurrencyService.instance.sourceLabel.isEmpty ? '' : '${CurrencyService.instance.sourceLabel} '}'
                  '${tr('kuruyla çevrildi')}'
                  '${CurrencyService.instance.rateDate == null ? '' : ' (${formatShortDate(CurrencyService.instance.rateDate!)})'}.',
                  style: AppText.body.copyWith(color: AppColors.text),
                ),
              ],
              const SizedBox(height: 16),
              // --- Özet kartları ---
              AppResponsiveGrid(
                maxColumns: 4,
                minItemWidth: 250,
                children: [
                  AppStatCard(
                    highlight: true,
                    icon: Icons.account_balance_wallet_rounded,
                    label: tr(yearlyMode ? 'Toplam harcama (yıllık)' : 'Toplam harcama (aylık)'),
                    value: money(total),
                    subtitle: tr('Aktif aboneliklere göre'),
                  ),
                  AppStatCard(
                    icon: Icons.calendar_view_month_rounded,
                    label: tr('Aylık ortalama'),
                    value: money(monthly),
                  ),
                  AppStatCard(
                    icon: Icons.calendar_month_rounded,
                    label: tr('Yıllık tahmini harcama'),
                    value: money(yearly),
                  ),
                  AppStatCard(
                    icon: Icons.workspace_premium_outlined,
                    label: tr('En yüksek abonelik gideri'),
                    value: expensive == null
                        ? '—'
                        : money(_monthlyCost(expensive, currency) * factor),
                    subtitle: expensive?.name ?? tr('Henüz abonelik yok'),
                  ),
                ],
              ),
              if (previous != null) ...[
                const SizedBox(height: 12),
                AppCard(
                  child: Row(
                    children: [
                      const Icon(Icons.history_rounded),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          '${tr(yearlyMode ? 'Geçen yıl kaydedilen ödemeler' : 'Geçen ay kaydedilen ödemeler')}: ${formatMoney(previous, currency)}',
                          style: AppText.body,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              if (savings > 0) ...[
                const SizedBox(height: 12),
                AppCard(
                  child: Row(
                    children: [
                      const Icon(Icons.savings_outlined, color: AppColors.success),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'İptal edilen aboneliklerden tahmini tasarruf',
                              style: AppText.bodyMuted,
                            ),
                            const SizedBox(height: 4),
                            Text(
                              '${formatMoney(savings, currency)} / ${tr('ay')} · ${formatMoney(savings * 12, currency)} / ${tr('yıl')}',
                              style: AppText.amount.copyWith(
                                color: AppColors.success,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 18),
              AppResponsiveGrid(
                maxColumns: 2,
                minItemWidth: 460,
                spacing: 16,
                children: [
                  _CategoryCard(
                    categories: categories,
                    total: categoryTotal,
                    currency: currency,
                    ratesMissing: ratesMissing,
                    empty: items.isEmpty,
                  ),
                  _ProjectionCard(
                    bars: bars,
                    currency: currency,
                    empty: items.isEmpty,
                  ),
                ],
              ),
              const SizedBox(height: 18),
              _PriceIncreaseCard(
                items: items,
                currency: currency,
                factor: factor,
                yearly: yearlyMode,
                costOf: (item) => _monthlyCost(item, currency),
              ),
              const SizedBox(height: 18),
              _ContributionCard(
                items: ranked,
                currency: currency,
                factor: factor,
                yearly: yearlyMode,
                costOf: (item) => _monthlyCost(item, currency),
              ),
            ],
          ),
        ),
      );
    },
  );

  double _monthlyCost(SubscriptionModel item, String currency) =>
      CurrencyService.convertAmount(
        _service.monthlyEquivalent(item),
        from: item.currency,
        to: currency,
        rates: CurrencyService.instance.rates,
      ) ??
      0;

  Future<void> _export(String format, String currency) async {
    final subscriptions = _service.subscriptions;
    final saved = format == 'csv'
        ? await ReportExportService.instance.exportCsv(
            currency: currency,
            subscriptions: subscriptions,
          )
        : await ReportExportService.instance.exportPdf(
            currency: currency,
            subscriptions: subscriptions,
            monthlyTotal: _service.monthlyTotalInCurrency(currency),
          );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          saved ? 'Rapor kaydedildi.' : 'Dışa aktarma iptal edildi.',
        ),
      ),
    );
  }
}

class _Bar {
  const _Bar({required this.month, required this.value, required this.projected});
  final DateTime month;

  /// null: o ay için kayıtlı ödeme yok (geçmiş aylar).
  final double? value;
  final bool projected;
}

/// "Aylık | Yıllık" seçici (48 px yüksekliğinde dokunma alanları).
class _PeriodSelector extends StatelessWidget {
  const _PeriodSelector({
    required this.labels,
    required this.selectedIndex,
    required this.onSelected,
  });
  final List<String> labels;
  final int selectedIndex;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) => Container(
    constraints: const BoxConstraints(maxWidth: 420),
    padding: const EdgeInsets.all(4),
    decoration: BoxDecoration(
      color: AppColors.surface,
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: AppColors.border),
    ),
    child: Row(
      children: [
        for (var i = 0; i < labels.length; i++)
          Expanded(
            child: Semantics(
              button: true,
              selected: i == selectedIndex,
              child: Material(
                color: i == selectedIndex
                    ? AppColors.primary
                    : Colors.transparent,
                borderRadius: BorderRadius.circular(12),
                child: InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () => onSelected(i),
                  child: Container(
                    constraints: const BoxConstraints(minHeight: 48),
                    alignment: Alignment.center,
                    child: Text(
                      labels[i],
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 17,
                        color: i == selectedIndex
                            ? AppColors.onPrimary
                            : AppColors.text,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    ),
  );
}

const _chartColors = <Color>[
  Color(0xFF6D28D9),
  Color(0xFFA78BFA),
  Color(0xFF4C1D95),
  Color(0xFFC4B5FD),
  Color(0xFF8B5CF6),
  Color(0xFF7E5BB8),
];

class _CategoryCard extends StatelessWidget {
  const _CategoryCard({
    required this.categories,
    required this.total,
    required this.currency,
    required this.ratesMissing,
    required this.empty,
  });
  final Map<String, double> categories;
  final double total;
  final String currency;
  final bool ratesMissing;
  final bool empty;

  @override
  Widget build(BuildContext context) => AppCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('Kategori Dağılımı', style: AppText.sectionTitle),
        const SizedBox(height: 16),
        if (empty)
          const Text(
            'Analiz oluşturmak için önce abonelik ekle.',
            style: AppText.bodyMuted,
          )
        else ...[
          Center(
            child: SizedBox(
              width: 220,
              height: 220,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  Positioned.fill(
                    child: CustomPaint(
                      painter: _DonutPainter(values: categories.values.toList()),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.all(44),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Text('Toplam', style: AppText.caption),
                        FittedBox(
                          child: Text(
                            ratesMissing ? '—' : formatMoney(total, currency),
                            style: AppText.amount.copyWith(fontSize: 24),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          for (final (i, entry) in categories.entries.indexed)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 7),
              child: Row(
                children: [
                  Container(
                    width: 14,
                    height: 14,
                    decoration: BoxDecoration(
                      color: _chartColors[i % _chartColors.length],
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(child: Text(entry.key, style: AppText.body)),
                  Text(
                    formatMoney(entry.value, currency),
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      color: AppColors.text,
                    ),
                  ),
                  const SizedBox(width: 10),
                  SizedBox(
                    width: 52,
                    child: Text(
                      '%${total == 0 ? 0 : (entry.value / total * 100).round()}',
                      textAlign: TextAlign.right,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: AppColors.primary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ],
    ),
  );
}

class _ProjectionCard extends StatelessWidget {
  const _ProjectionCard({
    required this.bars,
    required this.currency,
    required this.empty,
  });
  final List<_Bar> bars;
  final String currency;
  final bool empty;

  static const _pastColor = Color(0xFF9CA3AF);

  @override
  Widget build(BuildContext context) {
    final maxValue = bars.fold<double>(0, (m, b) => math.max(m, b.value ?? 0));
    final niceMax = _niceCeil(maxValue);
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Aylık Gider Projeksiyonu', style: AppText.sectionTitle),
          const SizedBox(height: 4),
          Text(
            '${tr('Tutarlar')}: ${currency == 'TRY' ? 'TL' : currency}',
            style: AppText.caption,
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 16,
            runSpacing: 6,
            children: const [
              _Legend(color: _pastColor, label: 'Geçmiş: kayıtlı ödemeler'),
              _Legend(color: AppColors.primary, label: 'Gelecek: projeksiyon'),
            ],
          ),
          const SizedBox(height: 14),
          if (empty)
            const Text('Gösterilecek gider yok.', style: AppText.bodyMuted)
          else
            SizedBox(
              height: 320,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Y ekseni: tutar ölçeği
                  Padding(
                    padding: const EdgeInsets.only(bottom: 30, top: 24),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        for (var i = 4; i >= 0; i--)
                          Text(
                            formatNumber(niceMax * i / 4),
                            style: AppText.axis,
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: LayoutBuilder(
                      builder: (context, c) {
                        // Değer ve ay etiketleri için yer ayır (yazı büyütülse de taşmasın).
                        final ts = MediaQuery.textScalerOf(context);
                        final reserved =
                            ts.scale(16) * 1.4 + ts.scale(14) * 1.4 + 16;
                        final plotHeight = math.max(
                          0.0,
                          c.maxHeight - reserved,
                        );
                        return Row(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            for (final bar in bars)
                              Expanded(
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 4,
                                  ),
                                  child: Column(
                                    mainAxisAlignment: MainAxisAlignment.end,
                                    children: [
                                      FittedBox(
                                        fit: BoxFit.scaleDown,
                                        child: Text(
                                          bar.value == null
                                              ? '—'
                                              : formatNumber(bar.value!),
                                          style: AppText.chartValue.copyWith(
                                            color: bar.projected
                                                ? AppColors.text
                                                : AppColors.muted,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(height: 4),
                                      // Gerçek sıfır / kayıt yok: sütun çizilmez.
                                      Container(
                                        height: niceMax <= 0 ||
                                                (bar.value ?? 0) <= 0
                                            ? 0
                                            : plotHeight *
                                                  (bar.value! / niceMax),
                                        decoration: BoxDecoration(
                                          color: bar.projected
                                              ? AppColors.primary
                                              : _pastColor,
                                          borderRadius:
                                              const BorderRadius.vertical(
                                                top: Radius.circular(8),
                                              ),
                                        ),
                                      ),
                                      const Divider(
                                        height: 1,
                                        thickness: 1.4,
                                        color: AppColors.border,
                                      ),
                                      const SizedBox(height: 6),
                                      FittedBox(
                                        fit: BoxFit.scaleDown,
                                        child: Text(
                                          shortMonth(bar.month.month),
                                          style: AppText.axis.copyWith(
                                            fontWeight: bar.month.month ==
                                                        DateTime.now().month &&
                                                    bar.month.year ==
                                                        DateTime.now().year
                                                ? FontWeight.w800
                                                : FontWeight.w500,
                                            color: AppColors.text,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                          ],
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  /// Ekseni okunur kılmak için tepe değeri yuvarlar (ör. 1468 -> 1500).
  static double _niceCeil(double v) {
    if (v <= 0) return 0;
    final exp = math.pow(10, (math.log(v) / math.ln10).floor()).toDouble();
    for (final step in [1.0, 1.5, 2.0, 2.5, 3.0, 4.0, 5.0, 6.0, 8.0, 10.0]) {
      if (step * exp >= v) return step * exp;
    }
    return 10 * exp;
  }
}

class _Legend extends StatelessWidget {
  const _Legend({required this.color, required this.label});
  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: 14,
        height: 14,
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(4),
        ),
      ),
      const SizedBox(width: 6),
      Text(label, style: AppText.caption.copyWith(color: AppColors.text)),
    ],
  );
}

/// Her aboneliğin toplam harcamaya katkısı: tutar, yüzde ve yatay çubuk.
/// Son [days] gün içindeki son fiyat artışı; yoksa null.
SubscriptionPriceChange? _lastIncrease(SubscriptionModel item, int days) {
  if (item.priceChanges.isEmpty) return null;
  final c = item.priceChanges.last;
  if (c.newAmount <= c.oldAmount) return null;
  if (DateTime.now().difference(c.changedAt).inDays > days) return null;
  return c;
}

/// Fiyatı artan abonelikler: eski → yeni fiyat, artış yüzdesi ve ek maliyet.
/// Artışın büyüklüğüne göre renk: %20 ve üzeri kırmızı, %10–20 turuncu, altı mor.
class _PriceIncreaseCard extends StatelessWidget {
  const _PriceIncreaseCard({
    required this.items,
    required this.currency,
    required this.factor,
    required this.yearly,
    required this.costOf,
  });
  final List<SubscriptionModel> items;
  final String currency;
  final double factor;
  final bool yearly;
  final double Function(SubscriptionModel) costOf;

  static (Color, Color) _tone(double pct) {
    if (pct >= 20) return (AppColors.danger, AppColors.dangerBg);
    if (pct >= 10) return (AppColors.warning, AppColors.warningBg);
    return (AppColors.primary, AppColors.surfaceAlt);
  }

  @override
  Widget build(BuildContext context) {
    final rows = <(SubscriptionModel, SubscriptionPriceChange)>[
      for (final item in items)
        if (_lastIncrease(item, 365) case final c?) (item, c),
    ]..sort((a, b) {
        final pa = a.$2.oldAmount > 0 ? a.$2.difference / a.$2.oldAmount : 0.0;
        final pb = b.$2.oldAmount > 0 ? b.$2.difference / b.$2.oldAmount : 0.0;
        return pb.compareTo(pa);
      });
    // Zamların getirdiği ek maliyet (gösterilen para biriminde, seçili döneme göre)
    var extra = 0.0;
    for (final (item, c) in rows) {
      if (c.newAmount > 0) extra += costOf(item) * (1 - c.oldAmount / c.newAmount);
    }
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: AppColors.dangerBg,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(Icons.trending_up_rounded, color: AppColors.danger, size: 26),
              ),
              const SizedBox(width: 12),
              const Expanded(
                child: Text('Fiyatı artan abonelikler', style: AppText.sectionTitle),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            rows.isEmpty
                ? 'Son 12 ayda fiyatı artan abonelik yok.'
                : '${tr('Son 12 ayda')} ${rows.length} ${tr('aboneliğin fiyatı arttı.')}',
            style: AppText.body.copyWith(color: AppColors.text),
          ),
          if (rows.isNotEmpty && extra > 0) ...[
            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(
                color: AppColors.dangerBg,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Text(
                '${yearly ? tr('Zamların yıllık ek maliyeti') : tr('Zamların aylık ek maliyeti')}: '
                '+${formatMoney(extra * factor, currency)}',
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                  color: AppColors.danger,
                ),
              ),
            ),
          ],
          for (final (item, c) in rows)
            Builder(
              builder: (context) {
                final pct = c.oldAmount > 0 ? c.difference / c.oldAmount * 100 : 0.0;
                final (fg, bg) = _tone(pct);
                return Container(
                  margin: const EdgeInsets.only(top: 12),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppColors.surface,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: bg, width: 2),
                  ),
                  child: Row(
                    children: [
                      ServiceBrandIcon(
                        serviceName: item.name,
                        size: 44,
                        category: item.category.label,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(item.name, style: AppText.itemName),
                            const SizedBox(height: 4),
                            Wrap(
                              crossAxisAlignment: WrapCrossAlignment.center,
                              spacing: 8,
                              runSpacing: 2,
                              children: [
                                Text(
                                  formatMoney(c.oldAmount, c.currency),
                                  style: const TextStyle(
                                    fontSize: 15.5,
                                    color: AppColors.muted,
                                    decoration: TextDecoration.lineThrough,
                                  ),
                                ),
                                const Icon(Icons.arrow_forward_rounded, size: 18, color: AppColors.muted),
                                Text(
                                  formatMoney(c.newAmount, c.currency),
                                  style: TextStyle(
                                    fontSize: 17,
                                    fontWeight: FontWeight.w800,
                                    color: fg,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '${formatLongDate(c.changedAt)} ${tr('tarihinde arttı')}',
                              style: AppText.caption.copyWith(color: AppColors.text),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                            decoration: BoxDecoration(
                              color: bg,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Text(
                              '+%${pct.round()}',
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w800,
                                color: fg,
                              ),
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            '+${formatMoney(c.difference, c.currency)}',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              color: fg,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                );
              },
            ),
        ],
      ),
    );
  }
}

class _ContributionCard extends StatelessWidget {
  const _ContributionCard({
    required this.items,
    required this.currency,
    required this.factor,
    required this.yearly,
    required this.costOf,
  });
  final List<SubscriptionModel> items;
  final String currency;
  final double factor;
  final bool yearly;
  final double Function(SubscriptionModel) costOf;

  @override
  Widget build(BuildContext context) {
    final total = items.fold<double>(0, (s, i) => s + costOf(i));
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            yearly ? 'Abonelik harcamaları (yıllık)' : 'Abonelik harcamaları (aylık)',
            style: AppText.sectionTitle,
          ),
          const SizedBox(height: 12),
          if (items.isEmpty)
            const Text('Abonelik listesi boş.', style: AppText.bodyMuted)
          else
            for (final item in items)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 9),
                child: Row(
                  children: [
                    ServiceBrandIcon(
                      serviceName: item.name,
                      size: 44,
                      category: item.category.label,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(item.name, style: AppText.itemName),
                              ),
                              Text(
                                formatMoney(costOf(item) * factor, currency),
                                style: AppText.amount.copyWith(
                                  fontSize: 20,
                                  color: _lastIncrease(item, 90) != null
                                      ? AppColors.danger
                                      : AppColors.text,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Row(
                            children: [
                              Expanded(
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(6),
                                  child: LinearProgressIndicator(
                                    value: total <= 0 ? 0 : costOf(item) / total,
                                    minHeight: 10,
                                    backgroundColor: AppColors.surfaceAlt,
                                    color: AppColors.primary,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 10),
                              SizedBox(
                                width: 52,
                                child: Text(
                                  '%${total <= 0 ? 0 : (costOf(item) / total * 100).round()}',
                                  textAlign: TextAlign.right,
                                  style: const TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.primary,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
        ],
      ),
    );
  }
}

class _DonutPainter extends CustomPainter {
  const _DonutPainter({required this.values});
  final List<double> values;

  @override
  void paint(Canvas canvas, Size size) {
    final total = values.fold<double>(0, (sum, value) => sum + value);
    if (total <= 0) return;
    final center = size.center(Offset.zero);
    final rect = Rect.fromCircle(
      center: center,
      radius: math.min(size.width, size.height) / 2 - 16,
    );
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 30
      ..strokeCap = StrokeCap.butt;
    var start = -math.pi / 2;
    for (var i = 0; i < values.length; i++) {
      final sweep = values[i] / total * math.pi * 2;
      paint.color = _chartColors[i % _chartColors.length];
      canvas.drawArc(rect, start, math.max(0, sweep - .02), false, paint);
      start += sweep;
    }
  }

  @override
  bool shouldRepaint(covariant _DonutPainter oldDelegate) =>
      oldDelegate.values != values;
}
