import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'translations.dart';

/// Uygulama dili: 'tr' (Türkçe) ya da 'en' (English).
/// İlk açılışta telefonun dili Türkçe ise Türkçe, değilse İngilizce seçilir;
/// Ayarlar → Dil'den değiştirilebilir.
class AppLanguage extends ChangeNotifier {
  AppLanguage._();
  static final AppLanguage instance = AppLanguage._();

  static const _key = 'subtrack.language';
  String _code = PlatformDispatcher.instance.locale.languageCode == 'tr' ? 'tr' : 'en';

  String get code => _code;
  bool get isEnglish => _code == 'en';

  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString(_key);
    if (saved == 'tr' || saved == 'en') _code = saved!;
    notifyListeners();
  }

  Future<void> setCode(String code) async {
    if (code == _code || (code != 'tr' && code != 'en')) return;
    _code = code;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key, code);
  }
}

/// Dil değişince (const olanlar dahil) tüm metinlerin yeniden çizilmesini sağlar.
class LanguageScope extends InheritedNotifier<AppLanguage> {
  LanguageScope({super.key, required super.child})
    : super(notifier: AppLanguage.instance);

  static AppLanguage of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<LanguageScope>()?.notifier ??
      AppLanguage.instance;
}

final _fragmentPattern = RegExp(
  '(?<![A-Za-zÇĞİÖŞÜçğıöşü0-9])(' +
      kTrEnFragments.map((f) => RegExp.escape(f.$1)).join('|') +
      ')(?![A-Za-zÇĞİÖŞÜçğıöşü0-9])',
);
final _fragmentMap = {for (final f in kTrEnFragments) f.$1: f.$2};

/// Türkçe metni seçili dile çevirir. Türkçe seçiliyse olduğu gibi döner.
/// Önce birebir sözlükte aranır; bulunamazsa (değişken içeren metinler)
/// bilinen ifadeler parça parça çevrilir. Sözlükte olmayan metin aynen kalır.
String tr(String text) {
  if (!AppLanguage.instance.isEnglish || text.isEmpty) return text;
  final exact = kTrEn[text];
  if (exact != null) return exact;
  return text.replaceAllMapped(
    _fragmentPattern,
    (m) => _fragmentMap[m.group(1)] ?? m.group(1)!,
  );
}
