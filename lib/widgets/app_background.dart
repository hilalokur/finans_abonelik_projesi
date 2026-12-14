import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// Tüm ekranların ortak zemini: düz, açık lavanta-beyaz (#F7F5FC), desensiz.
/// [imagePath], [overlayColor] ve [premiumDarkGradient] eski çağrılarla
/// uyumluluk için duruyor; açık temada kullanılmıyor.
class AppBackground extends StatelessWidget {
  const AppBackground({
    super.key,
    required this.child,
    this.imagePath = 'assets/images/4.jpg',
    this.overlayColor = const Color(0x00000000),
    this.premiumDarkGradient = false,
  });

  final Widget child;
  final String imagePath;
  final Color overlayColor;
  final bool premiumDarkGradient;

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: AppColors.background,
    child: child,
  );
}
