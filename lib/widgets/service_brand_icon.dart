import 'package:flutter/material.dart' as m show Text;
import 'package:flutter/material.dart' hide Text;
import 'package:simple_icons/simple_icons.dart';

/// Abonelik servisinin logosu.
///
/// Uygulamada paketlenmiş Simple Icons logoları (Netflix, Spotify, YouTube,
/// Apple Music, PlayStation) marka rengiyle çizilir. Logosu pakette olmayan
/// servisler için marka renginde, servis adının kısaltmasını taşıyan bir
/// kutucuk gösterilir. Tanınmayan servislerde kategoriye uygun ikon kullanılır.
class ServiceBrandIcon extends StatelessWidget {
  const ServiceBrandIcon({
    super.key,
    required this.serviceName,
    this.size = 56,
    this.category,
  });

  final String serviceName;
  final double size;

  /// Tanınmayan servisler için yedek ikon seçiminde kullanılır (ör. "Müzik").
  final String? category;

  static String _key(String name) =>
      name.toLowerCase().replaceAll(RegExp(r'[^a-z0-9ğüşöçı]'), '');

  /// Servis bu listede tanınıyor mu? (Ekstre analizinde logo/ikon seçimi için.)
  static bool isKnown(String name) => _brandFor(_key(name)) != null;

  @override
  Widget build(BuildContext context) {
    final brand = _brandFor(_key(serviceName));
    final radius = BorderRadius.circular(size * .26);
    if (brand == null) {
      return Semantics(
        label: serviceName,
        child: Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            color: const Color(0xFFEDE9FE),
            borderRadius: radius,
          ),
          child: Icon(
            _categoryIcon(category ?? serviceName),
            size: size * .55,
            color: const Color(0xFF6D28D9),
          ),
        ),
      );
    }
    return Semantics(
      label: serviceName,
      child: Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: brand.background,
          borderRadius: radius,
          border: brand.background == Colors.white
              ? Border.all(color: const Color(0xFFDDD6EB))
              : null,
        ),
        child: brand.icon != null
            ? Icon(brand.icon, size: size * .58, color: brand.foreground)
            : Padding(
                padding: EdgeInsets.all(size * .1),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: m.Text(
                    brand.label!,
                    maxLines: brand.label!.contains('\n') ? 2 : 1,
                    textAlign: TextAlign.center,
                    textScaler: TextScaler.noScaling,
                    style: TextStyle(
                      color: brand.foreground,
                      fontWeight: FontWeight.w900,
                      fontSize: size * .34,
                      height: 1.0,
                      letterSpacing: -.3,
                    ),
                  ),
                ),
              ),
      ),
    );
  }

  static IconData _categoryIcon(String text) {
    final t = text.toLowerCase();
    if (t.contains('müzik') || t.contains('music')) return Icons.music_note_rounded;
    if (t.contains('video') || t.contains('dizi') || t.contains('film')) {
      return Icons.movie_rounded;
    }
    if (t.contains('oyun') || t.contains('game')) return Icons.sports_esports_rounded;
    if (t.contains('bulut') || t.contains('cloud')) return Icons.cloud_rounded;
    if (t.contains('eğitim') || t.contains('education')) return Icons.school_rounded;
    if (t.contains('spor') || t.contains('gym') || t.contains('fitness')) {
      return Icons.fitness_center_rounded;
    }
    if (t.contains('alışveriş') || t.contains('market') || t.contains('shop')) {
      return Icons.shopping_bag_rounded;
    }
    if (t.contains('fatura') || t.contains('telekom') || t.contains('internet')) {
      return Icons.wifi_rounded;
    }
    if (t.contains('sağlık') || t.contains('health')) return Icons.favorite_rounded;
    return Icons.subscriptions_rounded;
  }
}

class _Brand {
  const _Brand({
    required this.background,
    required this.foreground,
    this.icon,
    this.label,
  });

  final Color background;
  final Color foreground;
  final IconData? icon;
  final String? label;
}

_Brand? _brandFor(String k) {
  bool has(String s) => k.contains(s);
  // Paketlenmiş gerçek logolar (Simple Icons)
  if (has('netflix')) {
    return _Brand(
      background: Color(0xFF000000),
      foreground: SimpleIconColors.netflix,
      icon: SimpleIcons.netflix,
    );
  }
  if (has('spotify')) {
    return _Brand(
      background: Colors.white,
      foreground: SimpleIconColors.spotify,
      icon: SimpleIcons.spotify,
    );
  }
  if (has('youtube')) {
    return _Brand(
      background: Colors.white,
      foreground: SimpleIconColors.youtube,
      icon: SimpleIcons.youtube,
    );
  }
  if (has('applemusic')) {
    return _Brand(
      background: Colors.white,
      foreground: SimpleIconColors.applemusic,
      icon: SimpleIcons.applemusic,
    );
  }
  if (has('playstation') || has('psplus')) {
    return _Brand(
      background: Colors.white,
      foreground: SimpleIconColors.playstation,
      icon: SimpleIcons.playstation,
    );
  }
  // Marka renginde kısaltmalı kutucuklar
  _Brand t(int bg, int fg, String label) =>
      _Brand(background: Color(bg), foreground: Color(fg), label: label);
  if (has('hbo')) return t(0xFF000000, 0xFFFFFFFF, 'HBO\nmax');
  if (has('blutv')) return t(0xFF0A1A3F, 0xFF40A9FF, 'BluTV');
  if (has('disney')) return t(0xFF0E1A4F, 0xFFFFFFFF, 'D+');
  if (has('prime') || has('amazon')) return t(0xFFFFFFFF, 0xFF1399FF, 'prime');
  if (has('appletv')) return t(0xFF000000, 0xFFFFFFFF, 'tv');
  if (has('icloud')) return t(0xFFFFFFFF, 0xFF3693F3, 'iCloud');
  // "Apple Servisleri": ekstrede yalnız APPLE.COM/BILL yazıyor, hangi hizmet olduğu bilinmiyor
  if (has('appleservis') || has('appleservices') || has('applecombill')) {
    return t(0xFF1D1D1F, 0xFFFFFFFF, 'Apple');
  }
  if (has('xbox') || has('gamepass')) return t(0xFF107C10, 0xFFFFFFFF, 'Xbox');
  if (has('exxen')) return t(0xFF000000, 0xFFFFC72C, 'exxen');
  if (k == 'gain' || k.startsWith('gain')) return t(0xFF000000, 0xFFF0445E, 'gain');
  if (has('tabii')) return t(0xFF000000, 0xFFFFFFFF, 'tabii');
  if (k == 'tod' || k.startsWith('tod') || has('bein')) return t(0xFF4A0F6B, 0xFFFFFFFF, 'TOD');
  if (k == 'tv' || has('tvplus')) return t(0xFF1D2B53, 0xFFFFC72C, 'TV+');
  if (has('mubi')) return t(0xFF000000, 0xFFFFFFFF, 'MUBI');
  if (has('puhutv')) return t(0xFFFFC72C, 0xFF000000, 'puhu');
  if (has('deezer')) return t(0xFFA238FF, 0xFFFFFFFF, 'deezer');
  if (has('fizy')) return t(0xFF000000, 0xFFFFC72C, 'fizy');
  if (has('tidal')) return t(0xFF000000, 0xFFFFFFFF, 'TIDAL');
  if (has('storytel')) return t(0xFFFF501F, 0xFFFFFFFF, 'Story\ntel');
  if (has('audible')) return t(0xFFF8991C, 0xFFFFFFFF, 'audible');
  if (has('duolingo')) return t(0xFF58CC02, 0xFFFFFFFF, 'duo');
  if (has('chatgpt') || has('openai')) return t(0xFF10A37F, 0xFFFFFFFF, 'GPT');
  if (has('claude') || has('anthropic')) return t(0xFFD97757, 0xFFFFFFFF, 'AI');
  if (has('googleone') || has('google')) return t(0xFFFFFFFF, 0xFF4285F4, 'G');
  if (has('microsoft') || has('office') || has('m365')) {
    return t(0xFFFFFFFF, 0xFFD83B01, 'M365');
  }
  if (has('adobe')) return t(0xFFFA0F00, 0xFFFFFFFF, 'Adobe');
  if (has('canva')) return t(0xFF00C4CC, 0xFFFFFFFF, 'Canva');
  if (has('dropbox')) return t(0xFF0061FF, 0xFFFFFFFF, 'Drop\nbox');
  if (has('linkedin')) return t(0xFF0A66C2, 0xFFFFFFFF, 'in');
  if (has('twitch')) return t(0xFF9146FF, 0xFFFFFFFF, 'twitch');
  if (has('discord')) return t(0xFF5865F2, 0xFFFFFFFF, 'Disc.');
  if (has('turkcell')) return t(0xFFFFC72C, 0xFF1D2B53, 'turk\ncell');
  if (has('vodafone')) return t(0xFFE60000, 0xFFFFFFFF, 'voda\nfone');
  if (has('türktelekom') || has('turktelekom')) {
    return t(0xFF00A0E0, 0xFFFFFFFF, 'TT');
  }
  if (has('superonline')) return t(0xFFFFC72C, 0xFF1D2B53, 'SOL');
  if (has('getir')) return t(0xFF5D3EBC, 0xFFFFD300, 'getir');
  if (has('yemeksepeti')) return t(0xFFEA004B, 0xFFFFFFFF, 'ys');
  if (has('trendyol')) return t(0xFFF27A1A, 0xFFFFFFFF, 'ty');
  if (has('hepsiburada')) return t(0xFFFF6000, 0xFFFFFFFF, 'hb');
  if (has('macfit')) return t(0xFF000000, 0xFFFFD400, 'MAC');
  return null;
}
