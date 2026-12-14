import '../l10n/app_language.dart';
import '../utils/format.dart';
import '../models/subscription.dart';
import 'app_preferences.dart';
import 'currency_service.dart';
import 'subscription_service.dart';
import 'usage_survey_service.dart';

enum AssistantAction { openSurvey, addSubscription, scanReceipt }

class AssistantReply {
  const AssistantReply(this.text, {this.suggestions = const [], this.action});
  final String text;
  final List<String> suggestions;
  final AssistantAction? action;
}

/// Kullanıcının kendi abonelik ve anket verileri üzerinden soruları yanıtlayan
/// asistan. Türkçe anahtar kelime ile niyet (intent) tespiti yapar, cevabı
/// uygulamadaki verilerden hesaplar; internet veya dış yapay zekâ servisi
/// gerektirmez, bu yüzden web'de ve emülatörde aynı şekilde çalışır.
class AssistantService {
  AssistantService._();
  static final AssistantService instance = AssistantService._();

  static const defaultSuggestions = [
    'Bu ay ne kadar harcadım?',
    'Yaklaşan ödemelerim neler?',
    'En pahalı aboneliğim hangisi?',
    'Nasıl tasarruf edebilirim?',
    'Gelecek ay ne kadar ödeyeceğim?',
  ];

  AssistantReply get welcome => const AssistantReply(
    'Merhaba! Ben abonelik asistanınım. Harcamaların, yaklaşan ödemeler, '
    'iptal önerileri veya belirli bir abonelik hakkında soru sorabilirsin.',
    suggestions: defaultSuggestions,
  );

  // ---- yardımcılar ------------------------------------------------------------

  static String _norm(String s) => s
      .toLowerCase()
      .replaceAll('ı', 'i')
      .replaceAll('İ', 'i')
      .replaceAll('i̇', 'i')
      .replaceAll('ş', 's')
      .replaceAll('ğ', 'g')
      .replaceAll('ü', 'u')
      .replaceAll('ö', 'o')
      .replaceAll('ç', 'c')
      .replaceAll(RegExp(r'[^a-z0-9+ ]'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();

  bool _has(String q, List<String> words) => words.any(q.contains);

  bool get _en => AppLanguage.instance.isEnglish;

  /// Dönem adı seçili dilde ve küçük harfle ("aylık" / "monthly").
  String _cycle(SubscriptionModel s) => tr(s.billingCycle).toLowerCase();

  String get _cur => AppPreferences.instance.currency;

  String _money(double v, [String? currency]) =>
      formatMoney(v, currency ?? _cur);

  double _monthlyIn(SubscriptionModel s) {
    final m = SubscriptionService.instance.monthlyEquivalent(s);
    return CurrencyService.instance.convert(m, from: s.currency, to: _cur) ?? m;
  }

  List<SubscriptionModel> get _active => SubscriptionService
      .instance
      .subscriptions
      .where((s) => s.isActive)
      .toList();

  String _date(DateTime d) =>
      '${d.day.toString().padLeft(2, '0')}.${d.month.toString().padLeft(2, '0')}.${d.year}';

  String _daysLeft(DateTime d) {
    final today = DateTime.now();
    final days = DateTime(
      d.year,
      d.month,
      d.day,
    ).difference(DateTime(today.year, today.month, today.day)).inDays;
    if (days == 0) return _en ? 'today' : 'bugün';
    if (days == 1) return _en ? 'tomorrow' : 'yarın';
    if (days < 0) return _en ? '${-days} days ago' : '${-days} gün önce';
    return _en ? 'in $days days' : '$days gün sonra';
  }

  SubscriptionModel? _mentioned(String q) {
    SubscriptionModel? best;
    var bestLen = 0;
    for (final s in SubscriptionService.instance.subscriptions) {
      final n = _norm(s.name);
      if (n.length < 3) continue;
      final first = n.split(' ').first;
      final hit = q.contains(n) || (first.length >= 4 && q.contains(first));
      if (hit && n.length > bestLen) {
        best = s;
        bestLen = n.length;
      }
    }
    return best;
  }

  // ---- cevaplama --------------------------------------------------------------

  AssistantReply answer(String question) {
    final q = _norm(question);
    if (q.isEmpty) return welcome;
    final active = _active;

    final sub = _mentioned(q);
    // Bir abonelik adı geçiyorsa ("Netflix'i iptal etmeli miyim?") o aboneliğe
    // özel cevap ver; geçmiyorsa genel iptal önerileri.
    if (sub != null) return _aboutSubscription(sub);
    if (_has(q, ['iptal', 'tasarruf', 'gereksiz', 'kullanmiyor', 'kapat', 'cancel', 'save', 'saving', 'unused', 'unsubscribe'])) {
      return _cancelAdvice();
    }

    if (_has(q, ['merhaba', 'selam', 'hey', 'naber', 'gunaydin', 'hello', 'hi ', 'good morning'])) {
      return welcome;
    }
    if (_has(q, ['tesekkur', 'sagol', 'eyvallah', 'thank', 'thanks'])) {
      return const AssistantReply(
        'Rica ederim! Başka bir sorun olursa buradayım.',
        suggestions: defaultSuggestions,
      );
    }
    if (active.isEmpty &&
        !_has(q, ['ekle', 'tara', 'fotograf', 'ocr', 'kur', 'dolar', 'euro', 'add', 'scan', 'photo', 'rate', 'dollar'])) {
      return const AssistantReply(
        'Henüz aktif aboneliğin yok. Bir abonelik ekleyince harcamalarını '
        'analiz edebilirim.',
        action: AssistantAction.addSubscription,
      );
    }
    if (_has(q, ['gelecek ay', 'onumuzdeki ay', 'sonraki ay', 'next month', 'coming month'])) {
      return _nextMonth();
    }
    if (_has(q, ['en pahali', 'en cok', 'en yuksek', 'en fazla', 'most expensive', 'highest', 'priciest'])) {
      return _ranked(expensiveFirst: true);
    }
    if (_has(q, ['en ucuz', 'en az', 'en dusuk', 'cheapest', 'lowest'])) {
      return _ranked(expensiveFirst: false);
    }
    if (_has(q, ['yaklasan', 'ne zaman', 'bu hafta', 'yarin', 'odeme gun', 'yenilen', 'takvim', 'upcoming', 'when', 'next payment', 'this week', 'tomorrow', 'renew', 'due'])) {
      return _upcoming();
    }
    if (_has(q, ['deneme', 'trial', 'ucretsiz', 'free'])) return _trials();
    if (_has(q, ['butce', 'limit', 'budget'])) return _budget();
    if (_has(q, ['kategori', 'dagilim', 'nereye', 'category', 'categories', 'breakdown'])) return _categories();
    if (_has(q, ['dolar', 'euro', 'kur', 'doviz', 'usd', 'eur', 'exchange', 'dollar', 'currency'])) {
      return _fx();
    }
    if (_has(q, ['yillik', 'senelik', 'bir yil', '1 yil', 'yearly', 'per year', 'annual', 'a year'])) {
      final total = active.fold<double>(0, (a, s) => a + _monthlyIn(s));
      return AssistantReply(
        _en
            ? 'Your active subscriptions add up to about ${_money(total * 12)} a year '
                  '(${_money(total)} a month).'
            : 'Aktif aboneliklerinin yıllık toplamı yaklaşık ${_money(total * 12)} '
                  '(aylık ${_money(total)}).',
        suggestions: const ['Hangi aboneliği iptal etmeliyim?', 'Kategorilere göre dağılım'],
      );
    }
    if (_has(q, ['kac abonelik', 'listele', 'hangi abonelik', 'aboneliklerim', 'tum abonelik', 'how many', 'list', 'my subscriptions', 'all subscriptions'])) {
      return _list();
    }
    if (_has(q, ['ekle', 'yeni abonelik', 'add', 'new subscription'])) {
      return const AssistantReply(
        'Yeni abonelik eklemek için formu açabilirsin. Formun üstündeki '
        '"Fotoğraf çek" ile faturadan da doldurabilirsin.',
        action: AssistantAction.addSubscription,
      );
    }
    if (_has(q, ['tara', 'fotograf', 'ocr', 'fatura', 'fis', 'ekstre', 'scan', 'photo', 'invoice', 'receipt', 'statement'])) {
      return const AssistantReply(
        'Ödeme belgesinin fotoğrafını çekersen servis adı, tutar ve tarihi '
        'OCR ile okuyup forma aktarırım.',
        action: AssistantAction.scanReceipt,
      );
    }
    if (_has(q, ['anket', 'kullanim', 'survey', 'usage'])) {
      return const AssistantReply(
        'Aylık kullanım anketinde her abonelik için ne sıklıkla kullandığını '
        'işaretliyorsun; ben de buna göre iptal veya plan önerisi çıkarıyorum.',
        action: AssistantAction.openSurvey,
      );
    }
    if (_has(q, ['ne kadar', 'toplam', 'harca', 'aylik', 'bu ay', 'masraf', 'odiyorum', 'how much', 'total', 'spend', 'monthly', 'this month', 'pay'])) {
      return _monthlyTotal();
    }
    return const AssistantReply(
      'Bunu tam anlayamadım. Şunlardan birini sorabilirsin: aylık toplam, '
      'yaklaşan ödemeler, en pahalı abonelik, iptal önerisi, bütçe durumu, '
      'döviz kuru ya da bir aboneliğin adı (ör. "Netflix ne kadar?").',
      suggestions: defaultSuggestions,
    );
  }

  /// Gelecek ay ödenecek tutar: aktif aboneliklerin bugünkü fiyatları ve ödeme
  /// periyotlarına göre o aya düşen ödemelerin toplamı (Analiz ekranındaki
  /// projeksiyonla aynı hesap; kesin tutar değildir).
  AssistantReply _nextMonth() {
    final now = DateTime.now();
    final month = DateTime(now.year, now.month + 1);
    final total = SubscriptionService.instance.projectedTotalInMonth(month, _cur);
    final name = _en
        ? const ['January', 'February', 'March', 'April', 'May', 'June', 'July',
            'August', 'September', 'October', 'November', 'December'][month.month - 1]
        : const ['Ocak', 'Şubat', 'Mart', 'Nisan', 'Mayıs', 'Haziran', 'Temmuz',
            'Ağustos', 'Eylül', 'Ekim', 'Kasım', 'Aralık'][month.month - 1];
    return AssistantReply(
      _en
          ? 'In $name ${month.year} you are expected to pay about ${_money(total)} for '
                'your ${_active.length} active subscriptions. This is an estimate based on '
                'current prices and billing cycles, not an exact amount.'
          : '$name ${month.year} ayında ${_active.length} aktif aboneliğin için yaklaşık '
                '${_money(total)} ödemen bekleniyor. Bu, bugünkü fiyatlar ve ödeme '
                'periyotlarına göre yapılmış bir tahmindir; kesin tutar değildir.',
      suggestions: const ['Yaklaşan ödemelerim neler?', 'Nasıl tasarruf edebilirim?'],
    );
  }

  AssistantReply _monthlyTotal() {
    final active = _active;
    final total = active.fold<double>(0, (a, s) => a + _monthlyIn(s));
    final top = [...active]..sort((a, b) => _monthlyIn(b).compareTo(_monthlyIn(a)));
    final share = total == 0 ? 0 : _monthlyIn(top.first) / total * 100;
    return AssistantReply(
      _en
          ? 'You pay about ${_money(total)} a month for ${active.length} active '
                'subscriptions, which is ${_money(total * 12)} a year. The biggest item is '
                '${top.first.name} (${_money(_monthlyIn(top.first))}, '
                '${share.toStringAsFixed(0)}% of the total).'
          : '${active.length} aktif aboneliğin için ayda yaklaşık ${_money(total)} '
                'ödüyorsun, bu yılda ${_money(total * 12)} eder. En büyük kalem '
                '${top.first.name} (${_money(_monthlyIn(top.first))}, toplamın '
                '%${share.toStringAsFixed(0)}\'i).',
      suggestions: const ['Hangi aboneliği iptal etmeliyim?', 'Yaklaşan ödemeler'],
    );
  }

  AssistantReply _ranked({required bool expensiveFirst}) {
    final list = [..._active]
      ..sort((a, b) => expensiveFirst
          ? _monthlyIn(b).compareTo(_monthlyIn(a))
          : _monthlyIn(a).compareTo(_monthlyIn(b)));
    final lines = list
        .take(3)
        .map((s) => '• ${s.name}: ${_en ? 'monthly' : 'aylık'} ${_money(_monthlyIn(s))}')
        .join('\n');
    return AssistantReply(
      _en
          ? 'Your ${expensiveFirst ? 'most expensive' : 'cheapest'} subscriptions:\n$lines'
          : '${expensiveFirst ? 'En pahalı' : 'En ucuz'} aboneliklerin:\n$lines',
      suggestions: const ['Hangi aboneliği iptal etmeliyim?', 'Bu ay ne kadar ödüyorum?'],
    );
  }

  AssistantReply _upcoming() {
    final now = DateTime.now();
    final soon = _active
        .where((s) => s.nextBillingDate.difference(now).inDays <= 30)
        .toList()
      ..sort((a, b) => a.nextBillingDate.compareTo(b.nextBillingDate));
    if (soon.isEmpty) {
      return const AssistantReply('Önümüzdeki 30 günde ödemen görünmüyor.');
    }
    final total = soon.fold<double>(
      0,
      (a, s) =>
          a +
          (CurrencyService.instance.convert(s.amount, from: s.currency, to: _cur) ??
              s.amount),
    );
    final lines = soon
        .map(
          (s) =>
              '• ${s.name}: ${_date(s.nextBillingDate)} (${_daysLeft(s.nextBillingDate)}) · ${_money(s.amount, s.currency)}',
        )
        .join('\n');
    return AssistantReply(
      _en
          ? 'Your payments in the next 30 days (total ${_money(total)}):\n$lines'
          : 'Önümüzdeki 30 gündeki ödemelerin (toplam ${_money(total)}):\n$lines',
      suggestions: const ['Bütçem ne durumda?', 'Bu ay ne kadar ödüyorum?'],
    );
  }

  AssistantReply _cancelAdvice() {
    final survey = UsageSurveyService.instance;
    final recs = survey.recommendations();
    if (recs.isEmpty) {
      return const AssistantReply(
        'İptal önerisi verebilmem için hangi aboneliği ne sıklıkla '
        'kullandığını bilmem gerekiyor. Aylık kullanım anketini doldurur musun? '
        '1 dakika sürer.',
        action: AssistantAction.openSurvey,
      );
    }
    final cancel = recs
        .where((r) => r.priority >= 2)
        .map((r) => '• ${r.subscription.name}: ${tr(r.type.label)}. ${tr(r.reason)}')
        .toList();
    final saving = survey.potentialYearlySaving(recs);
    if (cancel.isEmpty) {
      return const AssistantReply(
        'Anket cevaplarına göre aboneliklerini düzenli kullanıyorsun; şu an '
        'iptal etmeni önerdiğim bir abonelik yok.',
        suggestions: ['En pahalı aboneliğim hangisi?', 'Yaklaşan ödemeler'],
      );
    }
    return AssistantReply(
      _en
          ? 'Based on the usage survey, my suggestions:\n${cancel.join('\n')}'
                '${saving > 0 ? '\n\nIf you cancel the suggested ones you save about ${_money(saving)} a year.' : ''}'
          : 'Kullanım anketine göre önerilerim:\n${cancel.join('\n')}'
                '${saving > 0 ? '\n\nİptal önerilenleri kapatırsan yılda yaklaşık ${_money(saving)} tasarruf edersin.' : ''}',
      action: AssistantAction.openSurvey,
    );
  }

  AssistantReply _aboutSubscription(SubscriptionModel s) {
    final buf = StringBuffer(
      '${s.name}: ${_money(s.amount, s.currency)} / ${_cycle(s)}',
    );
    if (s.currency != _cur) {
      buf.write(' (${_en ? 'monthly' : 'aylık'} ≈ ${_money(_monthlyIn(s))})');
    }
    buf.write('.');
    if (!s.isActive) {
      buf.write(_en ? ' This subscription looks inactive.' : ' Bu abonelik pasif görünüyor.');
    } else {
      buf.write(
        _en
            ? ' Next payment ${_date(s.nextBillingDate)} (${_daysLeft(s.nextBillingDate)}).'
            : ' Sonraki ödeme ${_date(s.nextBillingDate)} (${_daysLeft(s.nextBillingDate)}).',
      );
    }
    if (s.priceChanges.isNotEmpty) {
      final c = s.priceChanges.last;
      buf.write(
        '${_en ? ' Last price change' : ' Son fiyat değişikliği'}: ${formatMoney(c.oldAmount, c.currency)} → ${formatMoney(c.newAmount, c.currency)}.',
      );
    }
    final history = UsageSurveyService.instance.history(s.id);
    if (history.isNotEmpty) {
      buf.write(
        _en
            ? ' Your last survey answer: "${tr(history.first.frequency.label).toLowerCase()}".'
            : ' Ankette son cevabın: "${history.first.frequency.label.toLowerCase()}".',
      );
      final rec = UsageSurveyService.instance.recommendations().where(
        (r) => r.subscription.id == s.id,
      );
      if (rec.isNotEmpty) {
        buf.write(
          _en
              ? ' My suggestion: ${tr(rec.first.type.label)}. ${tr(rec.first.reason)}'
              : ' Önerim: ${rec.first.type.label}. ${rec.first.reason}',
        );
      }
    } else {
      buf.write(
        _en
            ? ' You have no usage survey answers yet.'
            : ' Kullanım anketinde henüz cevabın yok.',
      );
    }
    return AssistantReply(
      buf.toString(),
      suggestions: const ['Hangi aboneliği iptal etmeliyim?', 'Yaklaşan ödemeler'],
    );
  }

  AssistantReply _trials() {
    final trials = _active.where((s) => s.trialEndDate != null).toList()
      ..sort((a, b) => a.trialEndDate!.compareTo(b.trialEndDate!));
    if (trials.isEmpty) {
      return const AssistantReply('Takip ettiğin ücretsiz deneme yok.');
    }
    return AssistantReply(
      _en
          ? 'Your free trials:\n${trials.map((s) => '• ${s.name}: ends ${_date(s.trialEndDate!)} (${_daysLeft(s.trialEndDate!)})').join('\n')}\n\n'
                'If you don\'t want them, remember to cancel before they end.'
          : 'Ücretsiz denemelerin:\n${trials.map((s) => '• ${s.name}: ${_date(s.trialEndDate!)} (${_daysLeft(s.trialEndDate!)}) bitiyor').join('\n')}\n\n'
                'İstemiyorsan bitmeden iptal etmeyi unutma.',
    );
  }

  AssistantReply _budget() {
    final budget = AppPreferences.instance.monthlyBudget;
    final total = _active.fold<double>(0, (a, s) => a + _monthlyIn(s));
    if (budget == null || budget <= 0) {
      return AssistantReply(
        _en
            ? 'You haven\'t set a monthly budget yet (Profile → Settings). Your monthly '
                  'subscription spending is ${_money(total)}.'
            : 'Henüz aylık bütçe belirlememişsin (Profil → Ayarlar). Şu an aylık '
                  'abonelik harcaman ${_money(total)}.',
      );
    }
    final pct = total / budget * 100;
    return AssistantReply(
      _en
          ? 'Your monthly budget is ${_money(budget)} and subscriptions cost ${_money(total)} '
                '(${pct.toStringAsFixed(0)}%). '
                '${pct > 100 ? 'You are ${_money(total - budget)} over budget.' : 'You have ${_money(budget - total)} left.'}'
          : 'Aylık bütçen ${_money(budget)}, abonelik harcaman ${_money(total)} '
                '(%${pct.toStringAsFixed(0)}). '
                '${pct > 100 ? 'Bütçeyi ${_money(total - budget)} aşıyorsun.' : 'Bütçede ${_money(budget - total)} payın var.'}',
      suggestions: const ['Hangi aboneliği iptal etmeliyim?'],
    );
  }

  AssistantReply _categories() {
    final map = SubscriptionService.instance.categoryBreakdownInCurrency(_cur);
    final total = map.values.fold<double>(0, (a, b) => a + b);
    if (total == 0) return const AssistantReply('Kategori verisi bulunamadı.');
    final entries = map.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    return AssistantReply(
      '${_en ? 'Your monthly spending by category' : 'Kategorilere göre aylık harcaman'}:\n'
      '${entries.map((e) => '• ${tr(e.key)}: ${_money(e.value)} (%${(e.value / total * 100).toStringAsFixed(0)})').join('\n')}',
    );
  }

  AssistantReply _fx() {
    final usd = CurrencyService.instance.convert(1, from: 'USD', to: 'TRY');
    final eur = CurrencyService.instance.convert(1, from: 'EUR', to: 'TRY');
    if (usd == null && eur == null) {
      return const AssistantReply('Döviz kurlarını şu an alamadım.');
    }
    final foreign = _active.where((s) => CurrencyService.normalizeCurrency(s.currency) != 'TRY');
    return AssistantReply(
      '${_en ? 'Reference rate' : 'Referans kur'} (${CurrencyService.instance.sourceLabel.isEmpty ? '-' : CurrencyService.instance.sourceLabel}): ${usd == null ? '' : '1 USD = ${formatRate(usd)} TL'}'
      '${eur == null ? '' : ', 1 EUR = ${formatRate(eur)} TL'}.'
      '${foreign.isEmpty ? '' : _en ? ' Your foreign-currency subscriptions (${foreign.map((s) => s.name).join(', ')}) get more expensive as the rate rises.' : ' Dövizli aboneliklerin (${foreign.map((s) => s.name).join(', ')}) kur arttıkça pahalanır.'}',
    );
  }

  AssistantReply _list() {
    final list = _active;
    return AssistantReply(
      '${_en ? 'You have ${list.length} active subscriptions' : '${list.length} aktif aboneliğin var'}:\n'
      '${list.map((s) => '• ${s.name} · ${_money(s.amount, s.currency)} / ${_cycle(s)}').join('\n')}',
      suggestions: const ['En pahalı aboneliğim hangisi?', 'Yaklaşan ödemeler'],
    );
  }
}
