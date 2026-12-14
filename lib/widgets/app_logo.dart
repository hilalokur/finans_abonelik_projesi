import 'package:flutter/material.dart';

/// Uygulamanın tek logosu. Telefon simgesi, web simgesi, açılış ve giriş
/// ekranı ile tanıtım videosu aynı görseli (assets/icons/app_logo.png) kullanır.
class AppLogo extends StatelessWidget {
  const AppLogo({super.key, this.size = 72, this.shadow = false});

  final double size;
  final bool shadow;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    // Logo açık renkli; açık zeminde kenarı kaybolmasın diye ince çerçeve + gölge.
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(size * .23),
      border: Border.all(color: const Color(0xFFDCD0FB)),
      boxShadow: [
        BoxShadow(
          color: const Color(0xFF6D28D9).withValues(alpha: shadow ? .28 : .14),
          blurRadius: shadow ? 28 : 14,
          offset: Offset(0, shadow ? 10 : 5),
        ),
      ],
    ),
    child: Image.asset(
      'assets/icons/app_logo.png',
      width: size,
      height: size,
      filterQuality: FilterQuality.high,
      semanticLabel: 'Akıllı Abonelik ve Finans Asistanı',
    ),
  );
}
