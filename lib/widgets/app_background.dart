import 'package:flutter/material.dart';

class AppBackground extends StatelessWidget {
  const AppBackground({
    super.key,
    required this.child,
    this.imagePath = 'assets/images/4.jpg',
    this.overlayColor = const Color(0xFFF8FAFC),
    this.premiumDarkGradient = false,
  });

  final Widget child;
  final String imagePath;
  final Color overlayColor;
  final bool premiumDarkGradient;

  @override
  Widget build(BuildContext context) {
    return ColoredBox(color: overlayColor, child: child);
  }
}
