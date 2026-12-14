import 'package:flutter/material.dart' hide Text;

import '../../models/subscription.dart';
import '../../services/subscription_service.dart';
import '../../services/usage_survey_service.dart';
import '../../theme/app_theme.dart';
import '../../widgets/app_background.dart';
import '../../widgets/app_components.dart';
import '../../l10n/app_language.dart';
import '../../utils/format.dart';
import '../../l10n/text.dart';

/// Aylık kullanım anketi + kullanım sıklığına göre tasarruf önerileri.
class UsageSurveyScreen extends StatefulWidget {
  const UsageSurveyScreen({super.key, this.showResultsFirst = false});
  final bool showResultsFirst;

  @override
  State<UsageSurveyScreen> createState() => _UsageSurveyScreenState();
}

class _UsageSurveyScreenState extends State<UsageSurveyScreen> {
  final _service = UsageSurveyService.instance;
  final Map<String, UsageFrequency> _freq = {};
  final Map<String, ValueRating> _value = {};
  late bool _showResults = widget.showResultsFirst;
  bool _saving = false;
  String? _error;

  static const _months = [
    'Ocak', 'Şubat', 'Mart', 'Nisan', 'Mayıs', 'Haziran',
    'Temmuz', 'Ağustos', 'Eylül', 'Ekim', 'Kasım', 'Aralık',
  ];

  @override
  void initState() {
    super.initState();
    _service.load().then((_) => _prefill());
  }

  void _prefill() {
    final month = UsageSurveyService.currentMonth;
    for (final s in _active) {
      final r = _service.responseFor(s.id, month);
      if (r != null) {
        _freq[s.id] = r.frequency;
        _value[s.id] = r.value;
      }
    }
    if (mounted) setState(() {});
  }

  List<SubscriptionModel> get _active =>
      SubscriptionService.instance.subscriptions.where((s) => s.isActive).toList();

  Future<void> _submit() async {
    final missing = _active.where(
      (s) => _freq[s.id] == null || _value[s.id] == null,
    );
    if (missing.isNotEmpty) {
      setState(() => _error = '${missing.first.name} için iki soruyu da cevapla.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    await _service.submit({
      for (final s in _active) s.id: (_freq[s.id]!, _value[s.id]!),
    });
    if (!mounted) return;
    setState(() {
      _saving = false;
      _showResults = true;
    });
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    return Scaffold(
      appBar: AppBar(
        title: Text(_showResults ? 'Tasarruf önerileri' : 'Kullanım anketi'),
      ),
      body: AppBackground(
        child: SafeArea(
          child: AnimatedBuilder(
            animation: Listenable.merge([_service, SubscriptionService.instance]),
            builder: (context, _) => ListView(
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 28),
              children: _showResults
                  ? _results()
                  : _survey('${_months[now.month - 1]} ${now.year}'),
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _survey(String monthLabel) {
    final active = _active;
    if (active.isEmpty) {
      return const [
        AppEmptyState(
          title: 'Aktif aboneliğin yok',
          message: 'Abonelik ekledikten sonra her ay kullanımını buradan değerlendirebilirsin.',
        ),
      ];
    }
    return [
      Text(
        '$monthLabel kullanım anketi',
        style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
      ),
      const SizedBox(height: 6),
      const Text(
        'Her abonelik için iki soru. Cevaplarına göre hangi aboneliğin parasına değdiğini '
        've nerede tasarruf edebileceğini gösteriyoruz.',
        style: TextStyle(color: AppColors.muted),
      ),
      const SizedBox(height: 16),
      for (final s in active) _question(s),
      if (_error != null) ...[
        Text(_error!, style: const TextStyle(color: AppColors.lavender)),
        const SizedBox(height: 10),
      ],
      AppGradientButton(
        onPressed: _saving ? null : _submit,
        isLoading: _saving,
        child: const Text(
          'Kaydet ve önerileri gör',
          style: TextStyle(fontWeight: FontWeight.w700),
        ),
      ),
      const SizedBox(height: 10),
      AppSecondaryButton(
        onPressed: () => setState(() => _showResults = true),
        child: const Text('Önceki önerilere bak'),
      ),
    ];
  }

  Widget _question(SubscriptionModel s) => AppCard(
    margin: const EdgeInsets.only(bottom: 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          s.name,
          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
        ),
        Text(
          '${formatMoney(s.amount, s.currency)} · ${tr(s.billingCycle)}',
          style: const TextStyle(color: AppColors.muted, fontSize: 15),
        ),
        const SizedBox(height: 12),
        const Text('Bu ay ne sıklıkla kullandın?'),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final f in UsageFrequency.values)
              ChoiceChip(
                label: Text(f.label),
                selected: _freq[s.id] == f,
                onSelected: (_) => setState(() {
                  _freq[s.id] = f;
                  _error = null;
                }),
              ),
          ],
        ),
        const SizedBox(height: 12),
        const Text('Ödediğin paraya değiyor mu?'),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final v in ValueRating.values)
              ChoiceChip(
                label: Text(v.label),
                selected: _value[s.id] == v,
                onSelected: (_) => setState(() {
                  _value[s.id] = v;
                  _error = null;
                }),
              ),
          ],
        ),
      ],
    ),
  );

  List<Widget> _results() {
    final recs = _service.recommendations();
    final saving = _service.potentialYearlySaving(recs);
    final currency = recs.isEmpty ? '' : recs.first.displayCurrency;
    if (recs.isEmpty) {
      return [
        const AppEmptyState(
          title: 'Henüz öneri yok',
          message: 'Önce bu ayın kullanım anketini doldur.',
        ),
        const SizedBox(height: 12),
        AppGradientButton(
          onPressed: () => setState(() => _showResults = false),
          child: const Text('Anketi doldur'),
        ),
      ];
    }
    return [
      AppResponsiveGrid(
        maxColumns: 2,
        minItemWidth: 280,
        children: [
          AppStatCard(
            icon: Icons.savings_outlined,
            label: tr('Potansiyel aylık tasarruf'),
            value: saving > 0
                ? formatMoney(saving / 12, currency.isEmpty ? 'TRY' : currency)
                : '—',
            valueStyle: AppText.heroAmount.copyWith(color: AppColors.success),
            subtitle: tr('İptal önerilen aboneliklerden (henüz gerçekleşmedi)'),
          ),
          AppStatCard(
            icon: Icons.calendar_month_rounded,
            label: tr('Potansiyel yıllık tasarruf'),
            value: saving > 0
                ? formatMoney(saving, currency.isEmpty ? 'TRY' : currency)
                : '—',
            valueStyle: AppText.heroAmount.copyWith(color: AppColors.success),
            subtitle: saving > 0
                ? tr('Önerileri uygularsan olası kazanç; gerçekleşmiş tasarruf değildir')
                : tr('Aboneliklerinin hepsini yeterince kullanıyorsun.'),
          ),
        ],
      ),
      const SizedBox(height: 14),
      for (final r in recs) _recCard(r),
      const SizedBox(height: 8),
      AppSecondaryButton(
        onPressed: () => setState(() => _showResults = false),
        child: const Text('Bu ayın cevaplarını düzenle'),
      ),
      const SizedBox(height: 10),
      const Text(
        'Öneriler son üç ayın cevaplarına göre hesaplanır: iki ay üst üste hiç kullanılmayan '
        'abonelik için iptal, kullanım başına maliyeti yüksek olan için daha ucuz paket, '
        'sık kullanılan aylık abonelik için yıllık plan önerilir.',
        style: TextStyle(color: AppColors.muted, fontSize: 14.5),
      ),
    ];
  }

  Widget _recCard(UsageRecommendation r) {
    final history = _service.history(r.subscription.id);
    final icon = switch (r.type) {
      RecommendationType.cancel => Icons.cancel_outlined,
      RecommendationType.watch => Icons.visibility_outlined,
      RecommendationType.downgrade => Icons.trending_down_rounded,
      RecommendationType.yearly => Icons.event_repeat_rounded,
      RecommendationType.keep => Icons.check_circle_outline,
    };
    return AppCard(
      margin: const EdgeInsets.only(bottom: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: AppColors.primaryLight, size: 26),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  r.subscription.name,
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 2),
                Text(
                  r.type.label,
                  style: TextStyle(
                    color: AppColors.primaryLight,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 4),
                Text(r.reason, style: const TextStyle(color: AppColors.muted)),
                if (r.yearlySaving != null) ...[
                  const SizedBox(height: 4),
                  Text(
                    '${tr('Yıllık tasarruf')}: ${formatMoney(r.yearlySaving!, r.displayCurrency, decimals: 0)}',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ],
                const SizedBox(height: 6),
                Text(
                  'Son cevaplar: ${history.map((h) => '${h.month.substring(5)}/${h.month.substring(2, 4)} ${h.frequency.label.toLowerCase()}').join(' · ')}',
                  style: const TextStyle(color: AppColors.muted, fontSize: 14.5),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
