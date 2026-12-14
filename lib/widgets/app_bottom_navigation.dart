import 'package:flutter/material.dart' hide Text;

import '../theme/app_theme.dart';
import 'app_logo.dart';
import '../l10n/text.dart';

/// Tasarımdaki beyaz alt menü: seçili sekme mor simge ve kalın yazıyla görünür.
/// HomeScreen'de tüm sekmelerin ve açılan tüm sayfaların altında sabit durur.
class AppBottomNavigation extends StatelessWidget {
  const AppBottomNavigation({
    super.key,
    required this.currentIndex,
    required this.onSelect,
  });

  final int currentIndex;
  final ValueChanged<int> onSelect;

  static const items = <(String, IconData, IconData)>[
    ('Ana Sayfa', Icons.home_outlined, Icons.home_rounded),
    ('Abonelikler', Icons.subscriptions_outlined, Icons.subscriptions_rounded),
    ('Takvim', Icons.calendar_today_outlined, Icons.calendar_today_rounded),
    ('Analiz', Icons.bar_chart_rounded, Icons.bar_chart_rounded),
    ('Profil', Icons.person_outline_rounded, Icons.person_rounded),
  ];

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: AppColors.surface,
      border: const Border(top: BorderSide(color: AppColors.border)),
      boxShadow: [
        BoxShadow(
          color: AppColors.primary.withValues(alpha: .06),
          blurRadius: 16,
          offset: const Offset(0, -4),
        ),
      ],
    ),
    child: SafeArea(
      top: false,
      child: SizedBox(
        height: 74,
        child: Row(
          children: List.generate(items.length, (index) {
            final selected = index == currentIndex;
            final (label, icon, selectedIcon) = items[index];
            final color = selected ? AppColors.primary : AppColors.muted;
            return Expanded(
              child: Semantics(
                button: true,
                selected: selected,
                label: label,
                child: InkWell(
                  onTap: () => onSelect(index),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 160),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: selected
                              ? AppColors.surfaceAlt
                              : Colors.transparent,
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: Icon(
                          selected ? selectedIcon : icon,
                          size: 26,
                          color: color,
                        ),
                      ),
                      const SizedBox(height: 3),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          label,
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: selected
                                ? FontWeight.w700
                                : FontWeight.w500,
                            color: color,
                          ),
                        ),
                      ),
                    ],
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


/// Geniş ekranlarda (bilgisayar, yatay tablet) kullanılan sol menü.
class AppSideNavigation extends StatelessWidget {
  const AppSideNavigation({
    super.key,
    required this.currentIndex,
    required this.onSelect,
  });

  final int currentIndex;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) => Container(
    width: 250,
    color: AppColors.surface,
    child: SafeArea(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 24, 20, 20),
            child: Row(
              children: [
                const AppLogo(size: 46),
                const SizedBox(width: 12),
                const Expanded(
                  child: Text(
                    'Akıllı Abonelik ve Finans Asistanı',
                    style: TextStyle(
                      fontSize: 15.5,
                      height: 1.25,
                      fontWeight: FontWeight.w800,
                      color: AppColors.text,
                    ),
                  ),
                ),
              ],
            ),
          ),
          for (var i = 0; i < AppBottomNavigation.items.length; i++)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 3),
              child: Semantics(
                button: true,
                selected: i == currentIndex,
                child: Material(
                  color: i == currentIndex
                      ? AppColors.surfaceAlt
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(14),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(14),
                    onTap: () => onSelect(i),
                    child: Container(
                      constraints: const BoxConstraints(minHeight: 54),
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      child: Row(
                        children: [
                          Icon(
                            i == currentIndex
                                ? AppBottomNavigation.items[i].$3
                                : AppBottomNavigation.items[i].$2,
                            color: i == currentIndex
                                ? AppColors.primary
                                : AppColors.muted,
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Text(
                              AppBottomNavigation.items[i].$1,
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: i == currentIndex
                                    ? FontWeight.w800
                                    : FontWeight.w600,
                                color: i == currentIndex
                                    ? AppColors.primary
                                    : AppColors.text,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    ),
  );
}
