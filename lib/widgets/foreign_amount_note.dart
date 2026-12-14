import 'package:flutter/material.dart' hide Text;

import '../l10n/app_language.dart';
import '../l10n/text.dart';
import '../services/currency_service.dart';
import '../theme/app_theme.dart';
import '../utils/format.dart';

/// Dövizli abonelik için TL karşılığı, kullanılan kur ve kur tarihi.
/// Kur alınamadıysa TL tutarı gösterilmez; kullanıcı bilgilendirilir.
class ForeignAmountNote extends StatelessWidget {
  const ForeignAmountNote({super.key, required this.amount, required this.currency});

  final double amount;
  final String currency;

  @override
  Widget build(BuildContext context) {
    final cur = CurrencyService.normalizeCurrency(currency);
    if (cur == 'TRY') return const SizedBox.shrink();
    return AnimatedBuilder(
      animation: CurrencyService.instance,
      builder: (context, _) {
        final fx = CurrencyService.instance;
        final tl = fx.convert(amount, from: cur, to: 'TRY');
        final rate = fx.convert(1, from: cur, to: 'TRY');
        if (tl == null || rate == null) {
          return Text(
            tr('TL karşılığı hesaplanamadı: döviz kuru alınamadı.'),
            style: const TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              color: AppColors.warning,
            ),
          );
        }
        final date = fx.rateDate;
        final source = fx.sourceLabel.isEmpty ? '' : ' (${fx.sourceLabel})';
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '≈ ${formatMoney(tl, 'TRY')}',
              style: const TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w800,
                color: AppColors.text,
              ),
            ),
            Text(
              '${tr('Kur')}: 1 $cur = ${formatRate(rate)} TL'
              '${date == null ? '' : ' · ${formatShortDate(date)}'}$source'
              '${fx.isStale ? ' · ${tr('son alınan kur')}' : ''}',
              style: AppText.caption.copyWith(color: AppColors.text),
            ),
          ],
        );
      },
    );
  }
}
