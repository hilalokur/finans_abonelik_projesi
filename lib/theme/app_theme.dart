import 'package:flutter/material.dart';

import '../services/app_preferences.dart';

/// Uygulamanın tek renk kaynağı: açık, ferah, profesyonel bankacılık görünümü.
/// Tüm ekranlar renkleri buradan okur; yeni sabit renk yazmayın.
class AppColors {
  static const background = Color(0xFFF7F5FC); // ana arka plan
  static const surface = Color(0xFFFFFFFF); // kart zemini
  static const surfaceSolid = Color(0xFFFFFFFF);
  static const surfaceAlt = Color(0xFFEDE9FE); // açık lavanta
  static const border = Color(0xFFDDD6EB); // kenarlık
  static const primary = Color(0xFF6D28D9); // ana mor
  static const secondary = Color(0xFF8B5CF6); // ikincil mor
  static const primaryDark = Color(0xFF5B21B6);
  static const onPrimary = Color(0xFFFFFFFF);

  /// Kullanıcının seçtiği vurgu rengi (Ayarlar > Görünüm).
  static Color get primaryLight => AppPreferences.instance.accentColor;
  static const lavender = Color(0xFF5B21B6); // lavanta zeminde koyu mor yazı
  static const text = Color(0xFF171224); // ana yazı
  static const muted = Color(0xFF494454); // ikincil yazı (beyazda ~9:1 kontrast)
  static const cyan = Color(0xFF8B5CF6);
  static const success = Color(0xFF16794A); // başarılı işlem
  static const successBg = Color(0xFFDCF3E6);
  static const danger = Color(0xFFB91C1C); // uyarı ve hata
  static const dangerBg = Color(0xFFFDE8E8);
  static const warning = Color(0xFF9A5B00); // açık zeminde okunur turuncu-kahve
  static const warningBg = Color(0xFFFFF4DE);

  /// Büyük finansal özet kartları için kontrollü mor geçiş.
  static const heroGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFF7C3AED), Color(0xFF5B21B6)],
  );
}

/// Ortak yazı stilleri (mantıksal piksel). Ekranlarda sabit fontSize yazmak
/// yerine bunları kullanın; kullanıcının yazı boyutu ayarıyla birlikte ölçeklenir.
class AppText {
  static const pageTitle = TextStyle(
    fontSize: 30,
    fontWeight: FontWeight.w800,
    color: AppColors.text,
    height: 1.15,
  );
  static const sectionTitle = TextStyle(
    fontSize: 22,
    fontWeight: FontWeight.w800,
    color: AppColors.text,
  );
  static const cardTitle = TextStyle(
    fontSize: 18,
    fontWeight: FontWeight.w700,
    color: AppColors.text,
  );
  static const body = TextStyle(fontSize: 16, color: AppColors.text);
  static const bodyMuted = TextStyle(fontSize: 16, color: AppColors.muted);
  static const caption = TextStyle(fontSize: 14.5, color: AppColors.muted);
  static const button = TextStyle(fontSize: 17, fontWeight: FontWeight.w700);
  static const itemName = TextStyle(
    fontSize: 18,
    fontWeight: FontWeight.w700,
    color: AppColors.text,
  );
  static const amount = TextStyle(
    fontSize: 22,
    fontWeight: FontWeight.w800,
    color: AppColors.text,
  );
  static const heroAmount = TextStyle(
    fontSize: 36,
    fontWeight: FontWeight.w800,
    color: AppColors.text,
    height: 1.1,
  );
  static const statNumber = TextStyle(
    fontSize: 32,
    fontWeight: FontWeight.w800,
    color: AppColors.text,
    height: 1.1,
  );
  static const chartValue = TextStyle(
    fontSize: 16,
    fontWeight: FontWeight.w800,
    color: AppColors.text,
  );
  static const axis = TextStyle(fontSize: 14, color: AppColors.muted);
}

class AppTheme {
  static ThemeData get darkTheme => darkThemeWith(AppColors.primaryLight);

  static ThemeData darkThemeWith(
    Color accent, {
    bool animationsEnabled = true,
  }) {
    const buttonShape = RoundedRectangleBorder(
      borderRadius: BorderRadius.all(Radius.circular(14)),
    );
    final base = ThemeData(
      useMaterial3: true,
      scaffoldBackgroundColor: AppColors.background,
      brightness: Brightness.light,
      primaryColor: AppColors.primary,
      // Dokunma alanları en az 48 x 48 (yaşlı kullanıcılar için kolay basım).
      materialTapTargetSize: MaterialTapTargetSize.padded,
      visualDensity: VisualDensity.standard,
      colorScheme: const ColorScheme.light(
        primary: AppColors.primary,
        secondary: AppColors.secondary,
        surface: AppColors.surfaceSolid,
        error: AppColors.danger,
        onPrimary: AppColors.onPrimary,
        onSecondary: AppColors.onPrimary,
        onSurface: AppColors.text,
        onSurfaceVariant: AppColors.muted,
        outline: AppColors.border,
      ),
      iconTheme: const IconThemeData(color: AppColors.primary, size: 26),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: AppColors.surface,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 18,
          vertical: 18,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: AppColors.border, width: 1.4),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: AppColors.border, width: 1.4),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: AppColors.primary, width: 2),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: AppColors.danger, width: 1.4),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: AppColors.danger, width: 2),
        ),
        hintStyle: const TextStyle(color: AppColors.muted, fontSize: 16),
        labelStyle: const TextStyle(color: AppColors.muted, fontSize: 16),
        floatingLabelStyle: const TextStyle(color: AppColors.primary),
        errorStyle: const TextStyle(
          color: AppColors.danger,
          fontSize: 14,
          fontWeight: FontWeight.w600,
        ),
        errorMaxLines: 3,
        prefixIconColor: AppColors.muted,
        suffixIconColor: AppColors.muted,
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          foregroundColor: AppColors.onPrimary,
          backgroundColor: AppColors.primary,
          minimumSize: const Size(48, 52),
          textStyle: AppText.button,
          padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 22),
          shape: buttonShape,
          elevation: 0,
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          foregroundColor: AppColors.onPrimary,
          backgroundColor: AppColors.primary,
          minimumSize: const Size(48, 52),
          textStyle: AppText.button,
          shape: buttonShape,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: AppColors.text,
          minimumSize: const Size(48, 52),
          textStyle: AppText.button,
          side: const BorderSide(color: AppColors.border, width: 1.4),
          shape: buttonShape,
          padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 18),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: AppColors.primary,
          minimumSize: const Size(48, 48),
          textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(minimumSize: const Size(48, 48)),
      ),
      progressIndicatorTheme: const ProgressIndicatorThemeData(
        color: AppColors.primary,
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? AppColors.onPrimary
              : null,
        ),
        trackColor: WidgetStateProperty.resolveWith(
          (states) =>
              states.contains(WidgetState.selected) ? AppColors.primary : null,
        ),
        trackOutlineColor: WidgetStateProperty.resolveWith(
          (states) =>
              states.contains(WidgetState.selected) ? AppColors.primary : null,
        ),
      ),
      sliderTheme: SliderThemeData(
        activeTrackColor: AppColors.primary,
        thumbColor: AppColors.primary,
        inactiveTrackColor: AppColors.primary.withValues(alpha: .2),
      ),
      chipTheme: const ChipThemeData(
        backgroundColor: AppColors.surface,
        selectedColor: AppColors.primary,
        labelStyle: TextStyle(color: AppColors.text, fontSize: 15),
        secondaryLabelStyle: TextStyle(color: AppColors.onPrimary),
        checkmarkColor: AppColors.onPrimary,
        side: BorderSide(color: AppColors.border),
        shape: StadiumBorder(),
        padding: EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: Colors.transparent,
        foregroundColor: AppColors.text,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        centerTitle: false,
        titleTextStyle: TextStyle(
          fontSize: 22,
          fontWeight: FontWeight.w800,
          color: AppColors.text,
        ),
      ),
      bottomNavigationBarTheme: const BottomNavigationBarThemeData(
        backgroundColor: AppColors.surfaceSolid,
        selectedItemColor: AppColors.primary,
        unselectedItemColor: AppColors.muted,
        type: BottomNavigationBarType.fixed,
        elevation: 0,
      ),
      dividerTheme: const DividerThemeData(color: AppColors.border),
      cardTheme: CardThemeData(
        color: AppColors.surface,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: const BorderSide(color: AppColors.border),
        ),
      ),
      listTileTheme: const ListTileThemeData(
        iconColor: AppColors.primary,
        textColor: AppColors.text,
        minVerticalPadding: 12,
        titleTextStyle: TextStyle(
          fontSize: 17,
          fontWeight: FontWeight.w600,
          color: AppColors.text,
        ),
        subtitleTextStyle: TextStyle(fontSize: 15, color: AppColors.muted),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: AppColors.text,
        contentTextStyle: const TextStyle(
          color: AppColors.onPrimary,
          fontSize: 16,
        ),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: AppColors.surfaceSolid,
        titleTextStyle: AppText.sectionTitle,
        contentTextStyle: AppText.body,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(22),
          side: const BorderSide(color: AppColors.border),
        ),
      ),
      tooltipTheme: const TooltipThemeData(
        textStyle: TextStyle(fontSize: 14, color: AppColors.onPrimary),
      ),
    );

    // Merkezi yazı ölçeği: normal metin 16, açıklama en az 14.
    final textTheme = base.textTheme
        .copyWith(
          displaySmall: const TextStyle(fontSize: 36, fontWeight: FontWeight.w800),
          headlineMedium: const TextStyle(fontSize: 30, fontWeight: FontWeight.w800),
          headlineSmall: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800),
          titleLarge: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
          titleMedium: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
          titleSmall: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
          bodyLarge: const TextStyle(fontSize: 17),
          bodyMedium: const TextStyle(fontSize: 16),
          bodySmall: const TextStyle(fontSize: 14.5),
          labelLarge: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
          labelMedium: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
          labelSmall: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
        )
        .apply(bodyColor: AppColors.text, displayColor: AppColors.text);

    return base.copyWith(
      pageTransitionsTheme: animationsEnabled
          ? const PageTransitionsTheme()
          : PageTransitionsTheme(
              builders: {
                for (final platform in TargetPlatform.values)
                  platform: _NoAnimationPageTransitionsBuilder(),
              },
            ),
      textTheme: textTheme,
    );
  }
}

class _NoAnimationPageTransitionsBuilder extends PageTransitionsBuilder {
  const _NoAnimationPageTransitionsBuilder();

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => child;
}
