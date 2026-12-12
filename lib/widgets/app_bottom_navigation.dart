import 'package:flutter/material.dart' hide Text;

import '../theme/app_theme.dart';
import '../l10n/text.dart';

class AppBottomNavigation extends StatelessWidget {
  const AppBottomNavigation({
    super.key,
    required this.currentIndex,
    required this.onSelect,
  });

  final int currentIndex;
  final ValueChanged<int> onSelect;

  static const _items = <(String, IconData)>[
    ('Özet', Icons.home_rounded),
    ('Abonelikler', Icons.subscriptions_rounded),
    ('Takvim', Icons.calendar_month_rounded),
    ('Analiz', Icons.analytics_rounded),
    ('Ayarlar', Icons.settings_outlined),
  ];

  @override
  Widget build(BuildContext context) => SafeArea(
    child: Padding(
      padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
      child: Container(
        height: 72,
        decoration: BoxDecoration(
          color: AppColors.surfaceSolid.withValues(alpha: .98),
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: const Color(0xFFE2E8F0)),
          boxShadow: [
            BoxShadow(
              color: const Color(0x14334155),
              blurRadius: 10,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Row(
          children: List.generate(_items.length, (index) {
            final selected = index == currentIndex;
            final (label, icon) = _items[index];
            return Expanded(
              child: Semantics(
                button: true,
                selected: selected,
                label: label,
                child: InkWell(
                  borderRadius: BorderRadius.circular(18),
                  onTap: () => onSelect(index),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    margin: const EdgeInsets.symmetric(
                      horizontal: 3,
                      vertical: 7,
                    ),
                    decoration: BoxDecoration(
                      color: selected
                          ? AppColors.primaryLight.withValues(alpha: .16)
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(17),
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          icon,
                          size: 21,
                          color: selected
                              ? AppColors.primaryLight
                              : AppColors.muted,
                        ),
                        const SizedBox(height: 3),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            label,
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: selected
                                  ? FontWeight.w700
                                  : FontWeight.w500,
                              color: selected
                                  ? AppColors.primaryLight
                                  : AppColors.muted,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          }),
        ),
      ),
    ),
  );
}
