import 'package:flutter/material.dart' hide Text;

import '../../models/subscription.dart';
import '../../services/subscription_service.dart';
import '../../theme/app_theme.dart';
import '../../services/app_preferences.dart';
import '../../utils/format.dart';
import '../../widgets/app_background.dart';
import '../../widgets/app_components.dart';
import '../../widgets/service_brand_icon.dart';
import 'subscription_detail_screen.dart';
import '../../l10n/text.dart';
import '../../l10n/app_language.dart';

class CalendarScreen extends StatefulWidget {
  const CalendarScreen({super.key});

  @override
  State<CalendarScreen> createState() => _CalendarScreenState();
}

class _CalendarScreenState extends State<CalendarScreen> {
  DateTime _month = DateTime(DateTime.now().year, DateTime.now().month);
  DateTime _selectedDate = DateUtils.dateOnly(DateTime.now());
  final _service = SubscriptionService.instance;

  void _changeMonth(int amount) {
    setState(() {
      _month = DateTime(_month.year, _month.month + amount);
      final lastDay = DateUtils.getDaysInMonth(_month.year, _month.month);
      _selectedDate = DateTime(
        _month.year,
        _month.month,
        _selectedDate.day.clamp(1, lastDay),
      );
    });
  }

  List<SubscriptionModel> _paymentsFor(DateTime day) => _service.subscriptions
      .where((item) => item.isActive)
      .where((item) => _nextDateInMonth(item, _month)?.day == day.day)
      .toList();

  DateTime? _nextDateInMonth(SubscriptionModel item, DateTime month) {
    var date = DateUtils.dateOnly(item.nextBillingDate);
    final first = DateTime(month.year, month.month);
    final afterLast = DateTime(month.year, month.month + 1);
    for (var guard = 0; guard < 500 && date.isBefore(first); guard++) {
      date = _advance(date, item.billingCycle);
    }
    if (!date.isBefore(afterLast) || date.isBefore(first)) return null;
    return date;
  }

  DateTime _advance(DateTime date, String cycle) {
    final normalized = cycle.toLowerCase();
    if (normalized.contains('hafta') || normalized.contains('week')) {
      return date.add(const Duration(days: 7));
    }
    if (normalized.contains('gün') || normalized.contains('day')) {
      return date.add(const Duration(days: 1));
    }
    final annual = normalized.contains('yıl') || normalized.contains('year');
    final target = DateTime(date.year, date.month + (annual ? 12 : 1), 1);
    final day = date.day.clamp(
      1,
      DateUtils.getDaysInMonth(target.year, target.month),
    );
    return DateTime(target.year, target.month, day);
  }

  @override
  Widget build(BuildContext context) => AppBackground(
    child: SafeArea(
      child: AnimatedBuilder(
        animation: _service,
        builder: (context, _) {
          final selectedPayments = _paymentsFor(_selectedDate);
          final upcoming =
              _service.subscriptions
                  .where(
                    (item) =>
                        item.isActive &&
                        !item.nextBillingDate.isBefore(DateTime.now()),
                  )
                  .toList()
                ..sort(
                  (a, b) => a.nextBillingDate.compareTo(b.nextBillingDate),
                );
          return ListView(
            padding: const EdgeInsets.fromLTRB(18, 18, 18, 28),
            children: [
              Semantics(
                header: true,
                child: const Text('Ödeme Takvimi', style: AppText.pageTitle),
              ),
              const SizedBox(height: 5),
              const Text(
                'Yenileme günlerini ay görünümünde takip et.',
                style: AppText.bodyMuted,
              ),
              const SizedBox(height: 16),
              // Seçili ayın planlanan ödemeleri (aktif aboneliklerin bugünkü fiyatlarıyla).
              AppStatCard(
                highlight: true,
                icon: Icons.event_note_rounded,
                label:
                    '${_monthName(_month.month)} ${_month.year} · ${tr('planlanan ödemeler')}',
                value: formatMoney(
                  _service.projectedTotalInMonth(
                    _month,
                    AppPreferences.instance.currency,
                  ),
                  AppPreferences.instance.currency,
                ),
                subtitle: tr('Aktif aboneliklerin bugünkü fiyatlarına göre'),
              ),
              const SizedBox(height: 16),
              AppCard(
                padding: const EdgeInsets.all(14),
                child: Column(
                  children: [
                    Row(
                      children: [
                        IconButton(
                          onPressed: () => _changeMonth(-1),
                          icon: const Icon(Icons.chevron_left_rounded),
                          tooltip: tr('Önceki ay'),
                        ),
                        Expanded(
                          child: Text(
                            '${_monthName(_month.month)} ${_month.year}',
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontSize: 21,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        IconButton(
                          onPressed: () => _changeMonth(1),
                          icon: const Icon(Icons.chevron_right_rounded),
                          tooltip: tr('Sonraki ay'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children:
                          const [
                                'Pzt',
                                'Sal',
                                'Çar',
                                'Per',
                                'Cum',
                                'Cmt',
                                'Paz',
                              ]
                              .map(
                                (day) => Expanded(
                                  child: Center(
                                    child: Text(
                                      day,
                                      style: TextStyle(
                                        color: AppColors.muted,
                                        fontSize: 14,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                ),
                              )
                              .toList(),
                    ),
                    const SizedBox(height: 8),
                    _monthGrid(),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              Text(
                '${_selectedDate.day} ${_monthName(_selectedDate.month)} ödemeleri',
                style: AppText.sectionTitle,
              ),
              const SizedBox(height: 10),
              if (selectedPayments.isEmpty)
                const AppCard(
                  child: Text(
                    'Bu tarihte planlı ödeme yok.',
                    style: TextStyle(color: AppColors.muted),
                  ),
                )
              else
                ...selectedPayments.map(
                  (item) =>
                      _paymentCard(item, date: _nextDateInMonth(item, _month)),
                ),
              const SizedBox(height: 18),
              const Text(
                'Yaklaşan ödemeler',
                style: AppText.sectionTitle,
              ),
              const SizedBox(height: 10),
              if (upcoming.isEmpty)
                const AppCard(
                  child: Text(
                    'Yaklaşan ödeme bulunmuyor.',
                    style: TextStyle(color: AppColors.muted),
                  ),
                )
              else
                ...upcoming.take(5).map(_paymentCard),
            ],
          );
        },
      ),
    ),
  );

  Widget _monthGrid() {
    final firstDay = DateTime(_month.year, _month.month);
    final startOffset = firstDay.weekday - 1;
    final gridStart = firstDay.subtract(Duration(days: startOffset));
    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: 42,
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 7,
        mainAxisSpacing: 3,
        crossAxisSpacing: 3,
        childAspectRatio: 1.05,
      ),
      itemBuilder: (context, index) {
        final date = gridStart.add(Duration(days: index));
        final isCurrentMonth = date.month == _month.month;
        final isSelected = DateUtils.isSameDay(date, _selectedDate);
        final isToday = DateUtils.isSameDay(date, DateTime.now());
        final hasPayment = isCurrentMonth && _paymentsFor(date).isNotEmpty;
        return InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: isCurrentMonth
              ? () => setState(() => _selectedDate = date)
              : null,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            decoration: BoxDecoration(
              color: isSelected
                  ? AppColors.primary
                  : hasPayment
                  ? AppColors.surfaceAlt
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: isToday && !isSelected
                    ? AppColors.primary
                    : Colors.transparent,
                width: 2,
              ),
            ),
            child: Semantics(
              label:
                  '${date.day}${hasPayment ? ', ${tr('ödeme var')}' : ''}',
              selected: isSelected,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Padding(
                  padding: const EdgeInsets.all(4),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '${date.day}',
                        style: TextStyle(
                          fontSize: 17,
                          color: isSelected
                              ? AppColors.onPrimary
                              : isCurrentMonth
                              ? AppColors.text
                              : const Color(0xFFA19CAD),
                          fontWeight: isToday || isSelected || hasPayment
                              ? FontWeight.w800
                              : FontWeight.w500,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Container(
                        width: 8,
                        height: 8,
                        decoration: BoxDecoration(
                          color: hasPayment
                              ? (isSelected
                                    ? AppColors.onPrimary
                                    : AppColors.primary)
                              : Colors.transparent,
                          shape: BoxShape.circle,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _paymentCard(SubscriptionModel item, {DateTime? date}) {
    final when = date ?? item.nextBillingDate;
    final today = DateTime.now();
    final past = when.isBefore(DateTime(today.year, today.month, today.day));
    return AppCard(
      margin: const EdgeInsets.only(bottom: 10),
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
          padding: const EdgeInsets.all(14),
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
                    Text(
                      '${formatLongDate(when)} · ${daysLeftLabel(when)}',
                      style: AppText.caption,
                    ),
                    const SizedBox(height: 6),
                    AppStatusChip(
                      label: past ? 'Geçmiş ödeme' : 'Yaklaşan ödeme',
                      color: past ? AppColors.muted : AppColors.primary,
                      background: past
                          ? const Color(0xFFEDEBF2)
                          : AppColors.surfaceAlt,
                      icon: past ? Icons.history_rounded : Icons.schedule_rounded,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Text(
                formatMoney(item.amount, item.currency),
                style: AppText.amount.copyWith(fontSize: 20),
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _monthName(int month) => const [
    'Ocak',
    'Şubat',
    'Mart',
    'Nisan',
    'Mayıs',
    'Haziran',
    'Temmuz',
    'Ağustos',
    'Eylül',
    'Ekim',
    'Kasım',
    'Aralık',
  ][month - 1];
}
