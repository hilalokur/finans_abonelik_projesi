import '../l10n/app_language.dart';

/// Para ve sayı biçimleri, seçili dile göre:
///   Türkçe:   1.468,77 TL
///   İngilizce: TRY 1,468.77
/// TRY her iki dilde de "TL" olarak, diğer para birimleri ISO koduyla gösterilir.
String formatMoney(double value, String currency, {int decimals = 2}) {
  final number = formatNumber(value.abs(), decimals: decimals);
  final sign = value < 0 ? '-' : '';
  final symbol = (currency == 'TRY' || currency == 'TL') ? 'TL' : currency;
  return AppLanguage.instance.isEnglish
      ? '$sign$symbol $number'
      : '$sign$number $symbol';
}

/// Binlik ayraçlı sayı (TR: 1.468,77 / EN: 1,468.77).
String formatNumber(double value, {int decimals = 0}) {
  final english = AppLanguage.instance.isEnglish;
  final fixed = value.toStringAsFixed(decimals);
  final parts = fixed.split('.');
  var whole = parts[0];
  final negative = whole.startsWith('-');
  if (negative) whole = whole.substring(1);
  final grouped = whole.replaceAllMapped(
    RegExp(r'\B(?=(\d{3})+(?!\d))'),
    (_) => english ? ',' : '.',
  );
  final out = decimals > 0
      ? '$grouped${english ? '.' : ','}${parts[1]}'
      : grouped;
  return negative ? '-$out' : out;
}

/// Döviz kuru: 1 USD = 42,1234 TL (4 basamak).
String formatRate(double rate) => formatNumber(rate, decimals: 4);

/// Kısa tarih: TR 05.12.2025 / EN 05/12/2025
String formatShortDate(DateTime date) {
  final sep = AppLanguage.instance.isEnglish ? '/' : '.';
  return '${date.day.toString().padLeft(2, '0')}$sep${date.month.toString().padLeft(2, '0')}$sep${date.year}';
}

/// "02 Ocak 2027" / "02 January 2027"
String formatLongDate(DateTime date) {
  final months = AppLanguage.instance.isEnglish ? _monthsEn : _monthsTr;
  return '${date.day.toString().padLeft(2, '0')} ${months[date.month - 1]} ${date.year}';
}

/// Kısa ay adı: "Oca" / "Jan"
String shortMonth(int month) {
  final list = AppLanguage.instance.isEnglish ? _shortEn : _shortTr;
  return list[(month - 1) % 12];
}

/// "Bugün", "Yarın", "5 gün kaldı" / "Today", "Tomorrow", "In 5 days"
String daysLeftLabel(DateTime date) {
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final day = DateTime(date.year, date.month, date.day);
  final diff = day.difference(today).inDays;
  final en = AppLanguage.instance.isEnglish;
  if (diff < 0) return en ? '${-diff} days ago' : '${-diff} gün önce';
  if (diff == 0) return en ? 'Today' : 'Bugün';
  if (diff == 1) return en ? 'Tomorrow' : 'Yarın';
  return en ? 'In $diff days' : '$diff gün kaldı';
}

const _monthsTr = [
  'Ocak', 'Şubat', 'Mart', 'Nisan', 'Mayıs', 'Haziran',
  'Temmuz', 'Ağustos', 'Eylül', 'Ekim', 'Kasım', 'Aralık',
];
const _monthsEn = [
  'January', 'February', 'March', 'April', 'May', 'June',
  'July', 'August', 'September', 'October', 'November', 'December',
];
const _shortTr = [
  'Oca', 'Şub', 'Mar', 'Nis', 'May', 'Haz', 'Tem', 'Ağu', 'Eyl', 'Eki', 'Kas', 'Ara',
];
const _shortEn = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];
