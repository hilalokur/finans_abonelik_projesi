import 'dart:typed_data';

import 'package:flutter/material.dart' hide Text;
import 'package:file_picker/file_picker.dart';
import 'package:image_picker/image_picker.dart';

import '../../models/subscription.dart';
import '../../services/ai_api_service.dart';
import '../../services/notification_service.dart';
import '../../services/push_notification_service.dart';
import '../../services/statement_store.dart';
import '../../services/subscription_service.dart';
import '../../theme/app_theme.dart';
import '../../widgets/app_background.dart';
import '../../widgets/app_components.dart';
import 'add_subscription_screen.dart';
import '../../l10n/text.dart';
import '../../l10n/app_language.dart';

/// Ekstre görsellerinden OCR + yinelenen ödeme tespiti + gider tahmini.
class AiStatementScreen extends StatefulWidget {
  const AiStatementScreen({super.key});

  @override
  State<AiStatementScreen> createState() => _AiStatementScreenState();
}

class _AiStatementScreenState extends State<AiStatementScreen> {
  final _picker = ImagePicker();
  bool _processing = false;
  String? _error;
  AiStatementAnalysis? _result;
  int _selectedCount = 0;
  bool _merged = false;

  /// İşlem listesinde seçili kart/ekstre (null: tümü).
  String? _groupFilter;

  /// Bağlı backend sürümü: null = ulaşılamadı, 'eski' = eski backend.
  String? _server;
  bool _serverChecked = false;

  Future<void> _checkServer() async {
    final v = await AiApiService.instance.serverVersion();
    if (!mounted) return;
    setState(() {
      _server = v;
      _serverChecked = true;
    });
  }

  @override
  void initState() {
    super.initState();
    _checkServer();
    StatementStore.instance.load().then((saved) {
      if (saved != null && mounted && _result == null) {
        setState(() => _result = saved);
      }
    });
  }

  /// Galeriden bir ya da birden çok ekstre görseli.
  Future<void> _pickImages() async {
    setState(() => _error = null);
    try {
      final files = await _picker.pickMultiImage(imageQuality: 95);
      if (files.isEmpty || !mounted) return;
      await _analyze([for (final f in files) (await f.readAsBytes(), f.name)]);
    } catch (_) {
      _fail('Görseller seçilemedi.');
    }
  }

  /// Dosyalardan bir ekstre: PDF, CSV (banka hareketleri) ya da görsel.
  /// Her seçilen dosya öncekilerle birleştirildiği için birden çok dosya
  /// sırayla eklenebilir.
  Future<void> _pickFile() async {
    setState(() => _error = null);
    try {
      final file = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: const ['pdf', 'csv', 'png', 'jpg', 'jpeg'],
      );
      if (file == null || !mounted) return;
      await _analyze([(await file.readAsBytes(), file.name)]);
    } catch (_) {
      _fail('Dosya seçilemedi.');
    }
  }

  Future<void> _analyze(List<(Uint8List, String)> images) async {
    try {
      setState(() {
        _processing = true;
        _selectedCount = images.length;
      });
      final api = AiApiService.instance;
      final fresh = await api.analyzeStatements(images);
      // Okunamayan dosyalar (ör. şifreli PDF) kullanıcıya bildirilir.
      final unread = [
        for (final g in (fresh.raw['gorseller'] ?? const []) as List)
          if (g is Map && g['hata'] != null) '${g['dosya']}: ${g['hata']}',
      ];
      // Her işleme geldiği dosyanın adı eklenir (eski backend eklemiyorsa):
      // böylece farklı ekstreler ekranda ayrı kutularda görünür.
      var freshTagged = fresh;
      if (images.length == 1) {
        final list = (fresh.raw['transactions'] ?? const []) as List;
        var changed = false;
        for (final t in list) {
          if (t is Map && t['kaynak'] == null) {
            t['kaynak'] = images.first.$2;
            changed = true;
          }
        }
        if (changed) {
          freshTagged = AiStatementAnalysis.fromJson(
            fresh.raw,
            imageCount: fresh.imageCount,
          );
        }
      }
      final previous = _result;
      AiStatementAnalysis result = freshTagged;
      var merged = false;
      if (previous != null && previous.rawTransactions.isNotEmpty) {
        // Önceki ekstrelerle birleştir; aynı işlem iki kez sayılmaz (sunucuda).
        result = await api.analyzeTransactions(
          [...previous.rawTransactions, ...freshTagged.rawTransactions],
          imageCount: previous.imageCount + freshTagged.imageCount,
        );
        merged = true;
      }
      // Ekstreler yüklendikleri sırayla gösterilsin: önceki sıra + yeni gelenler.
      final order = <String>[if (merged && previous != null) ...previous.groupOrder];
      for (final t in [
        if (merged && previous != null) ...previous.transactions,
        ...freshTagged.transactions,
        ...result.transactions,
      ]) {
        if (!order.contains(t.groupKey)) order.add(t.groupKey);
      }
      try {
        result.raw['grup_sirasi'] = order;
      } catch (_) {
        // salt okunur harita: sıra tarihe göre kalır
      }
      await StatementStore.instance.save(result);
      // En az 2 farklı ayda görülen abonelikler listeye kendiliğinden eklenir.
      final priceUpdated = _applyPriceChanges(result);
      final autoAdded = _autoAddRecurring(result);
      if (!mounted) return;
      final notes = [
        if (autoAdded.isNotEmpty)
          '${autoAdded.join(', ')} aboneliklerine eklendi (2 ayda görüldü).',
        if (priceUpdated.isNotEmpty)
          '${priceUpdated.join(', ')} fiyatı güncellendi.',
        for (final c in result.subscriptions)
          if (c.priceNew != null &&
              c.priceOld != null &&
              c.priceNew! > c.priceOld! &&
              (autoAdded.contains(c.merchant) || priceUpdated.contains(c.merchant)))
            'Zam: ${_priceLine(c)}',
      ];
      if (notes.isNotEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            duration: const Duration(seconds: 6),
            content: Text(notes.join('\n')),
          ),
        );
      }
      setState(() {
        _result = result;
        _merged = merged;
        _groupFilter = null;
        _processing = false;
        _error = unread.isEmpty ? null : 'Okunamayan dosya: ${unread.join(' · ')}';
      });
    } on AiApiException catch (e) {
      _fail(e.message);
    } catch (_) {
      _fail(
        'AI sunucusuna ulaşılamadı (${AiApiService.baseUrl}). '
        'Bilgisayarda backend klasöründe "uvicorn main:app --host 0.0.0.0 --port 8000" '
        'komutuyla sunucuyu başlattığından emin ol.',
      );
    }
  }

  Future<void> _clearSaved() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Kayıtlı ekstreler silinsin mi?'),
        content: const Text(
          'Okunan işlemler ve analiz sonucu bu cihazdan silinir. '
          'Eklediğin abonelikler silinmez.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Vazgeç')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Sil')),
        ],
      ),
    );
    if (ok != true) return;
    await StatementStore.instance.clear();
    if (!mounted) return;
    setState(() {
      _result = null;
      _merged = false;
      _groupFilter = null;
    });
  }

  static String _norm(String v) => v
      .toLowerCase()
      .replaceAll('ı', 'i')
      .replaceAll(RegExp(r'[^a-z0-9ğüşöç]'), '');

  /// Aday zaten aboneliklerde var mı (adı benziyorsa)?
  bool _alreadyAdded(AiSubscriptionCandidate c) => _findExisting(c) != null;

  SubscriptionModel? _findExisting(AiSubscriptionCandidate c) {
    final n = _norm(c.merchant);
    if (n.length < 3) return null;
    for (final s in SubscriptionService.instance.subscriptions) {
      final a = _norm(s.name), b = _norm(s.service);
      if ((a.length >= 3 && (a.contains(n) || n.contains(a))) ||
          (b.length >= 3 && (b.contains(n) || n.contains(b)))) {
        return s;
      }
    }
    return null;
  }

  String _priceLine(AiSubscriptionCandidate c) =>
      '${c.merchant}: ${c.priceOld!.toStringAsFixed(2)} → ${c.priceNew!.toStringAsFixed(2)} '
      '${c.currency == 'TRY' ? 'TL' : c.currency}'
      '${c.pricePct == null ? '' : ' (${c.pricePct! >= 0 ? '+' : '-'}%${c.pricePct!.abs().toStringAsFixed(0)})'}';

  /// Ekstrede görülen son ödemeden sonraki ödeme tarihi.
  static DateTime? _nextAfter(DateTime? last, String cycle) {
    if (last == null) return null;
    final today = DateTime.now();
    final start = DateTime(today.year, today.month, today.day);
    var steps = 1;
    var next = SubscriptionService.advanceFrom(last, cycle, steps);
    while (next.isBefore(start) && steps < 1000) {
      next = SubscriptionService.advanceFrom(last, cycle, ++steps);
    }
    return next;
  }

  /// Listede olan aboneliğin ekstrede fiyatı değiştiyse tutarı günceller
  /// (fiyat geçmişine kaydedilir) ve bildirim gönderir. Ekstrede daha yeni
  /// bir ödeme görüldüyse sonraki ödeme tarihini de ileri alır.
  List<String> _applyPriceChanges(AiStatementAnalysis r) {
    final changed = <String>[];
    for (final c in r.subscriptions) {
      final existing = _findExisting(c);
      if (existing == null) continue;
      // yeni ödeme görüldü: sonraki ödeme tarihi ileri alınır
      final next = _nextAfter(c.lastDate, existing.billingCycle);
      var current = existing;
      if (next != null && next.isAfter(existing.nextBillingDate)) {
        current = existing.copyWith(nextBillingDate: next);
        if (c.priceNew == null ||
            (existing.amount - c.priceNew!).abs() < 0.01) {
          SubscriptionService.instance.updateSubscription(current);
        }
      }
      if (c.priceNew == null || c.priceOld == null) continue;
      if ((existing.amount - c.priceNew!).abs() < 0.01) continue; // zaten güncel
      SubscriptionService.instance.updateSubscription(
        current.copyWith(amount: c.priceNew),
      );
      final up = c.priceNew! > c.priceOld!;
      PushNotificationService.instance.showNow(
        tr(up ? 'Fiyat artışı' : 'Fiyat değişikliği'),
        _priceLine(c),
      );
      changed.add(c.merchant);
    }
    return changed;
  }

  /// Adayın görüldüğü farklı ay sayısı (aynı kartta).
  int _distinctMonths(AiStatementAnalysis r, AiSubscriptionCandidate c) {
    final n = _norm(c.merchant);
    return {
      for (final t in r.transactions)
        if (t.date != null &&
            _norm(t.merchant) == n &&
            (c.card == null || t.card == null || t.card == c.card))
          (t.date!.year, t.date!.month),
    }.length;
  }

  static SubscriptionCategory _categoryFor(String name) {
    final n = name.toLowerCase();
    if (n.contains('spotify') || n.contains('music') || n.contains('müzik')) {
      return SubscriptionCategory.music;
    }
    if (n.contains('xbox') || n.contains('playstation') || n.contains('game')) {
      return SubscriptionCategory.gaming;
    }
    if (n.contains('icloud') || n.contains('google one') || n.contains('dropbox')) {
      return SubscriptionCategory.cloud;
    }
    if (n.contains('amazon') || n.contains('trendyol') || n.contains('hepsiburada')) {
      return SubscriptionCategory.shopping;
    }
    if (n.contains('adobe') || n.contains('microsoft') || n.contains('notion') ||
        n.contains('chatgpt')) {
      return SubscriptionCategory.productivity;
    }
    if (n.contains('netflix') || n.contains('youtube') || n.contains('disney') ||
        n.contains('hbo') || n.contains('exxen') || n.contains('blutv') ||
        n.contains('gain') || n.contains('prime video')) {
      return SubscriptionCategory.entertainment;
    }
    return SubscriptionCategory.other;
  }

  /// En az 2 farklı ayın ekstresinde görülen ve listede olmayan abonelikleri
  /// otomatik ekler; tek ayda görülenler kullanıcının onayını (⊕) bekler.
  /// Eklenenlerin adlarını döndürür.
  List<String> _autoAddRecurring(AiStatementAnalysis r) {
    final added = <String>[];
    for (final c in r.subscriptions) {
      if (c.singlePayment || c.occurrences < 2) continue;
      if (_alreadyAdded(c)) continue;
      if (_distinctMonths(r, c) < 2) continue;
      final p = c.period.toLowerCase();
      final cycle = p.contains('yıl')
          ? 'Yıllık'
          : p.contains('hafta')
          ? 'Haftalık'
          : p.contains('3')
          ? ''
          : 'Aylık';
      if (cycle.isEmpty) continue; // 3 aylık vb.: kullanıcı kendisi eklesin
      final last = c.lastDate ?? DateTime.now();
      final today = DateTime.now();
      var steps = 1;
      var next = SubscriptionService.advanceFrom(last, cycle, steps);
      while (next.isBefore(DateTime(today.year, today.month, today.day)) &&
          steps < 1000) {
        next = SubscriptionService.advanceFrom(last, cycle, ++steps);
      }
      final name = c.merchant;
      final item = SubscriptionModel(
        id: 'ekstre-${DateTime.now().microsecondsSinceEpoch}-${added.length}',
        name: name,
        service: name,
        category: _categoryFor(name),
        amount: c.lastAmount,
        currency: c.currency == 'TL' ? 'TRY' : c.currency,
        billingCycle: cycle,
        nextBillingDate: next,
        startDate: DateTime.now(),
        description:
            'Ekstre analizinden otomatik eklendi (${_distinctMonths(r, c)} ayda görüldü)'
            '${c.card == null ? '' : ' · Ödeme kartı: ${c.card}'}',
        logoText: name.length > 1
            ? name.substring(0, 2).toUpperCase()
            : name.toUpperCase(),
        accentColor: const Color(0xFF8B5CF6),
        priceChanges: c.priceOld != null && c.priceNew != null
            ? [
                SubscriptionPriceChange(
                  oldAmount: c.priceOld!,
                  newAmount: c.priceNew!,
                  currency: c.currency == 'TL' ? 'TRY' : c.currency,
                  changedAt: c.priceDate ?? DateTime.now(),
                ),
              ]
            : const [],
      );
      SubscriptionService.instance.addSubscription(item);
      if (c.priceOld != null && c.priceNew != null) {
        PushNotificationService.instance.showNow(
          tr(c.priceNew! > c.priceOld! ? 'Fiyat artışı' : 'Fiyat değişikliği'),
          _priceLine(c),
        );
      }
      NotificationService.instance.subscriptionAdded(item);
      PushNotificationService.instance.showNow(
        tr('Abonelik eklendi'),
        tr('$name aboneliği listene eklendi.'),
      );
      added.add(name);
    }
    return added;
  }

  void _fail(String message) {
    if (!mounted) return;
    setState(() {
      _processing = false;
      _error = message;
    });
  }

  Future<void> _addSubscription(AiSubscriptionCandidate c) async {
    final last = c.lastDate ?? DateTime.now();
    var next = last.add(Duration(days: c.period == 'yıllık' ? 365 : 30));
    while (next.isBefore(DateTime.now())) {
      next = next.add(Duration(days: c.period == 'yıllık' ? 365 : 30));
    }
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => AddSubscriptionScreen(
          initialServiceName: c.merchant,
          initialAmount: c.lastAmount,
          initialCurrency: c.currency,
          initialRenewalDate: next,
          initialDescription:
              'Ekstre analizinden eklendi (${c.occurrences} ödeme, güven %${(c.confidence * 100).round()})'
              '${c.card == null ? '' : ' · Ödeme kartı: ${c.card}'}',
        ),
      ),
    );
    if (mounted) setState(() {});
  }

  String _money(double v, [String currency = 'TL']) =>
      '${v.toStringAsFixed(2)} ${currency == 'TRY' ? 'TL' : currency}';

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Ekstre Analizi (AI)')),
    body: AppBackground(
      child: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 28),
          children: [
            AppCard(
              child: Column(
                children: [
                  Icon(
                    Icons.auto_awesome_rounded,
                    size: 46,
                    color: AppColors.primaryLight,
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Ekstre yükle (görsel / PDF / CSV)',
                    style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 7),
                  if (_serverChecked) ...[
                    _ServerBanner(version: _server, onRetry: _checkServer),
                    const SizedBox(height: 12),
                  ],
                  const Text(
                    'Birkaç aylık ekstre görselini birlikte seç. Sistem işlemleri OCR ile okur, '
                    'yinelenen ödemeleri makine öğrenmesiyle bulur ve gelecek ayların '
                    'abonelik giderini tahmin eder.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: AppColors.muted),
                  ),
                  const SizedBox(height: 18),
                  AppGradientButton(
                    onPressed: _processing ? null : _pickImages,
                    isLoading: _processing,
                    child: Text(
                      _result == null ? 'Ekstre görselleri seç' : 'Görsel ekle',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                  const SizedBox(height: 10),
                  AppSecondaryButton(
                    onPressed: _processing ? null : _pickFile,
                    child: const Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(Icons.upload_file_rounded, size: 18),
                        SizedBox(width: 8),
                        Text('PDF / CSV dosyası seç'),
                      ],
                    ),
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'Ekran görüntüsü, bankanın PDF ekstresi ya da internet bankacılığından '
                    'indirilen hareket dosyası (CSV). Birden çok dosya ekleyebilirsin; hepsi birleştirilir.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: AppColors.muted, fontSize: 12),
                  ),
                  if (_result != null && !_processing) ...[
                    const SizedBox(height: 8),
                    Text(
                      _merged
                          ? 'Yeni ekstre öncekilerle birleştirildi. Analiz tüm ekstreler üzerinden yenilendi.'
                          : 'Yüklediğin ekstreler kayıtlı. Yeni ekstre eklersen öncekilerle birleştirilir.',
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: AppColors.muted, fontSize: 12),
                    ),
                    TextButton(
                      onPressed: _clearSaved,
                      child: const Text('Kayıtlı ekstreleri temizle'),
                    ),
                  ],
                  if (_processing) ...[
                    const SizedBox(height: 12),
                    Text(
                      '$_selectedCount dosya işleniyor, bu birkaç saniye sürebilir…',
                      style: const TextStyle(color: AppColors.muted),
                    ),
                  ],
                ],
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: 14),
              AppCard(
                child: Text(
                  _error!,
                  style: const TextStyle(color: AppColors.lavender),
                ),
              ),
            ],
            if (_result != null) ..._buildResult(_result!),
          ],
        ),
      ),
    ),
  );

  List<Widget> _buildResult(AiStatementAnalysis r) {
    final f = r.forecast;
    final maxTotal = [
      ...f.history.map((e) => e.total),
      ...f.forecast.map((e) => e.total),
    ].fold<double>(1, (a, b) => b > a ? b : a);
    return [
      const SizedBox(height: 18),
      Row(
        children: [
          _Stat(label: 'Dosya', value: '${r.imageCount}'),
          const SizedBox(width: 10),
          _Stat(label: 'Okunan işlem', value: '${r.transactions.length}'),
          const SizedBox(width: 10),
          _Stat(label: 'Abonelik', value: '${r.subscriptions.length}'),
        ],
      ),
      const SizedBox(height: 20),
      const Text(
        'Tespit edilen abonelikler',
        style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
      ),
      const SizedBox(height: 10),
      if (r.subscriptions.isEmpty)
        const AppCard(
          child: Text(
            'Ekstrede abonelik bulunamadı. Daha fazla ay yüklersen tekrar eden ödemeler de bulunur.',
            style: TextStyle(color: AppColors.muted),
          ),
        ),
      for (final s in r.subscriptions)
        AppCard(
          margin: const EdgeInsets.only(bottom: 10),
          padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      s.merchant,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (s.card != null && r.cards.length > 1) ...[
                      const SizedBox(height: 2),
                      Row(
                        children: [
                          const Icon(Icons.credit_card_rounded, size: 14, color: AppColors.muted),
                          const SizedBox(width: 4),
                          Expanded(
                            child: Text(
                              s.card!,
                              style: const TextStyle(color: AppColors.muted, fontSize: 12),
                            ),
                          ),
                        ],
                      ),
                    ],
                    const SizedBox(height: 4),
                    Text(
                      '${s.period} · ${s.newSubscription ? 'yeni abonelik olabilir' : s.singlePayment ? 'tek ekstrede görüldü' : '${s.occurrences} ödeme'} · son ${_money(s.lastAmount, s.currency)}${s.lastDate == null ? '' : ' (${_date(s.lastDate)})'}'
                      '${s.priceChangeText != null ? ' · fiyat: ${s.priceChangeText}' : (s.priceChanged ? ' · fiyat değişmiş' : '')}'
                      '${s.active ? '' : ' · iptal edilmiş olabilir (son ödeme eski)'}',
                      style: const TextStyle(color: AppColors.muted, fontSize: 13),
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Expanded(
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(4),
                            child: LinearProgressIndicator(
                              value: s.confidence,
                              minHeight: 6,
                              backgroundColor: AppColors.surfaceAlt,
                              color: AppColors.primaryLight,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          'güven %${(s.confidence * 100).round()}',
                          style: const TextStyle(fontSize: 12, color: AppColors.muted),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              if (_alreadyAdded(s))
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 8),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.check_circle, color: Colors.greenAccent),
                      SizedBox(height: 2),
                      Text('Eklendi', style: TextStyle(fontSize: 11, color: AppColors.muted)),
                    ],
                  ),
                )
              else
                IconButton(
                  tooltip: tr('Abonelik olarak ekle'),
                  icon: Icon(Icons.add_circle_outline, color: AppColors.primaryLight),
                  onPressed: () => _addSubscription(s),
                ),
            ],
          ),
        ),
      if (f.history.isNotEmpty) ...[
        const SizedBox(height: 14),
        const Text(
          'Aylık abonelik gideri ve tahmin',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 4),
        Text(
          'Tahmin: ${f.modelLabel}'
          '${f.mape != null ? ' · geriye dönük test hatası (MAPE) %${f.mape!.toStringAsFixed(1)}' : ''}'
          ' · dövizli tutarlar güncel kurla TL\'ye çevrildi',
          style: const TextStyle(color: AppColors.muted, fontSize: 13),
        ),
        const SizedBox(height: 10),
        AppCard(
          child: Column(
            children: [
              for (final m in f.history.length > 6
                  ? f.history.sublist(f.history.length - 6)
                  : f.history)
                _Bar(label: m.month, value: m.total, max: maxTotal, forecast: false),
              for (final m in f.forecast)
                _Bar(label: m.month, value: m.total, max: maxTotal, forecast: true),
            ],
          ),
        ),
      ],
      const SizedBox(height: 14),
      ..._transactionGroups(r),
    ];
  }

  static const _groupColors = [
    Color(0xFF8B5CF6),
    Color(0xFF14B8A6),
    Color(0xFFF97316),
    Color(0xFF0EA5E9),
    Color(0xFFEC4899),
  ];

  static const _monthNames = [
    'Ocak', 'Şubat', 'Mart', 'Nisan', 'Mayıs', 'Haziran',
    'Temmuz', 'Ağustos', 'Eylül', 'Ekim', 'Kasım', 'Aralık',
  ];

  String _date(DateTime? d) => d == null
      ? '-'
      : '${d.day.toString().padLeft(2, '0')}.${d.month.toString().padLeft(2, '0')}.${d.year}';

  /// İşlemleri kart/ekstre bazında, yüklenme sırasıyla gruplar.
  List<(String, List<AiTransaction>)> _groups(AiStatementAnalysis r) {
    final byKey = <String, List<AiTransaction>>{};
    for (final t in r.transactions) {
      byKey.putIfAbsent(t.groupKey, () => []).add(t);
    }
    final order = [
      for (final k in r.groupOrder)
        if (byKey.containsKey(k)) k,
      for (final k in byKey.keys)
        if (!r.groupOrder.contains(k)) k,
    ];
    return [for (final k in order) (k, byKey[k]!)];
  }

  /// Grubun başlığı: kart adı; kart bulunamadıysa "Ekstre N".
  String _groupTitle(String key, List<AiTransaction> items, int index) =>
      items.first.card ?? 'Ekstre ${index + 1}';

  /// Grubun en çok işlem içeren ayı, ör. "Ağustos 2026".
  String _groupPeriod(List<AiTransaction> items) {
    final counts = <(int, int), int>{};
    for (final t in items) {
      if (t.date == null) continue;
      final k = (t.date!.year, t.date!.month);
      counts[k] = (counts[k] ?? 0) + 1;
    }
    if (counts.isEmpty) return '';
    final best = counts.entries.reduce((a, b) => b.value > a.value ? b : a).key;
    return '${_monthNames[best.$2 - 1]} ${best.$1}';
  }

  /// Ekstre tarihleri: ekstrede yazan dönem; yoksa ilk ve son işlem tarihi.
  String _groupDates(List<AiTransaction> items) {
    final p = items.first.statementPeriod;
    if (p != null && p.isNotEmpty) return p.replaceAll(' - ', ' – ');
    final dates = [
      for (final t in items)
        if (t.date != null) t.date!,
    ]..sort();
    if (dates.isEmpty) return '';
    return dates.first == dates.last
        ? _date(dates.first)
        : '${_date(dates.first)} – ${_date(dates.last)}';
  }

  List<Widget> _transactionGroups(AiStatementAnalysis r) {
    final groups = _groups(r);
    if (groups.isEmpty) return const [];
    final subMerchants = {
      for (final s in r.subscriptions) s.merchant.toLowerCase(),
    };
    bool isSub(AiTransaction t) =>
        t.knownSubscription || subMerchants.contains(t.merchant.toLowerCase());
    final keys = [for (final g in groups) g.$1];
    final filter = keys.contains(_groupFilter) ? _groupFilter : null;
    final total = r.transactions.length;

    return [
      const SizedBox(height: 18),
      Row(
        children: [
          Expanded(
            child: Text(
              'Okunan işlemler ($total)',
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
            ),
          ),
          Text(
            '${groups.length} ekstre',
            style: const TextStyle(color: AppColors.muted, fontSize: 13),
          ),
        ],
      ),
      if (groups.length > 1) ...[
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            ChoiceChip(
              label: Text('Tümü ($total)'),
              selected: filter == null,
              onSelected: (_) => setState(() => _groupFilter = null),
            ),
            for (var i = 0; i < groups.length; i++)
              ChoiceChip(
                avatar: Icon(
                  Icons.credit_card_rounded,
                  size: 16,
                  color: _groupColors[i % _groupColors.length],
                ),
                label: Text(
                  '${_groupTitle(groups[i].$1, groups[i].$2, i)} · ${_groupPeriod(groups[i].$2)} (${groups[i].$2.length})',
                ),
                selected: filter == groups[i].$1,
                onSelected: (_) =>
                    setState(() => _groupFilter = groups[i].$1),
              ),
          ],
        ),
      ],
      const SizedBox(height: 12),
      for (var i = 0; i < groups.length; i++)
        if (filter == null || filter == groups[i].$1)
          _groupCard(
            index: i,
            key: groups[i].$1,
            items: groups[i].$2,
            isSub: isSub,
            expanded: filter != null || i == 0,
          ),
    ];
  }

  Widget _groupCard({
    required int index,
    required String key,
    required List<AiTransaction> items,
    required bool Function(AiTransaction) isSub,
    required bool expanded,
  }) {
    final color = _groupColors[index % _groupColors.length];
    final title = _groupTitle(key, items, index);
    final period = _groupDates(items);
    final subCount = {
      for (final t in items)
        if (isSub(t)) t.merchant.toLowerCase(),
    }.length;
    // Grup toplamı (TL); dövizli işlemler ayrıca yazılır.
    final tl = items
        .where((t) => t.amount != null && (t.currency == 'TRY' || t.currency == 'TL'))
        .fold<double>(0, (a, t) => a + t.amount!);
    final source = items.first.card == null ? items.first.source : null;
    final subtitle = [
      if (period.isNotEmpty) period,
      '${items.length} işlem',
      if (subCount > 0) '$subCount abonelik',
      if (source != null) source,
    ].join(' · ');

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: AppCard(
        padding: EdgeInsets.zero,
        child: Theme(
          data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
          child: ExpansionTile(
            key: PageStorageKey('ekstre-$key-$expanded'),
            initiallyExpanded: expanded,
            leading: CircleAvatar(
              radius: 18,
              backgroundColor: color.withValues(alpha: 0.22),
              foregroundColor: color,
              child: Text(
                title.trim().isEmpty ? '?' : title.trim()[0].toUpperCase(),
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
            ),
            title: Text(
              title,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            subtitle: Text(
              subtitle,
              style: const TextStyle(color: AppColors.muted, fontSize: 12),
            ),
            trailing: Text(
              _money(tl, 'TL'),
              style: const TextStyle(fontWeight: FontWeight.w800),
            ),
            childrenPadding: const EdgeInsets.only(bottom: 8),
            children: [
              for (final t in items)
                ListTile(
                  dense: true,
                  title: Row(
                    children: [
                      Flexible(
                        child: Text(t.merchant, overflow: TextOverflow.ellipsis),
                      ),
                      if (isSub(t)) ...[
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: color.withValues(alpha: 0.2),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            AppLanguage.instance.isEnglish
                                ? 'Subscription'
                                : 'Abonelik',
                            style: TextStyle(fontSize: 11, color: color),
                          ),
                        ),
                      ],
                    ],
                  ),
                  subtitle: Text(_date(t.date)),
                  trailing: Text(
                    t.amount == null ? '-' : _money(t.amount!, t.currency),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.label, required this.value});
  final String label, value;

  @override
  Widget build(BuildContext context) => Expanded(
    child: AppCard(
      padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 8),
      child: Column(
        children: [
          Text(
            value,
            style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 4),
          Text(
            label,
            style: const TextStyle(color: AppColors.muted, fontSize: 12),
          ),
        ],
      ),
    ),
  );
}

class _Bar extends StatelessWidget {
  const _Bar({
    required this.label,
    required this.value,
    required this.max,
    required this.forecast,
  });
  final String label;
  final double value, max;
  final bool forecast;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      children: [
        SizedBox(
          width: 64,
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12,
              color: forecast ? AppColors.lavender : AppColors.muted,
              fontWeight: forecast ? FontWeight.w700 : FontWeight.w400,
            ),
          ),
        ),
        Expanded(
          child: LayoutBuilder(
            builder: (context, c) => Align(
              alignment: Alignment.centerLeft,
              child: Container(
                height: 14,
                width: c.maxWidth * (max == 0 ? 0 : value / max),
                decoration: BoxDecoration(
                  color: forecast
                      ? AppColors.primaryLight.withValues(alpha: .45)
                      : AppColors.primaryLight,
                  borderRadius: BorderRadius.circular(4),
                  border: forecast
                      ? Border.all(color: AppColors.primaryLight)
                      : null,
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 8),
        SizedBox(
          width: 92,
          child: Text(
            '${value.toStringAsFixed(0)} TL${forecast ? ' *' : ''}',
            textAlign: TextAlign.right,
            style: const TextStyle(fontSize: 12),
          ),
        ),
      ],
    ),
  );
}

/// Ekstre ekranının üstünde: hangi backend'e bağlı olunduğu.
class _ServerBanner extends StatelessWidget {
  const _ServerBanner({required this.version, required this.onRetry});
  final String? version;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final ok = version != null && version != 'eski';
    final color = ok ? const Color(0xFF22C55E) : const Color(0xFFF87171);
    final text = version == null
        ? 'Sunucuya ulaşılamadı (${AiApiService.baseUrl}). Backend klasöründe BACKEND_BASLAT.bat ile başlat.'
        : version == 'eski'
        ? 'ESKİ backend çalışıyor (${AiApiService.baseUrl}). Tüm siyah pencereleri kapat, yeni klasördeki BACKEND_BASLAT.bat ile başlat.'
        : 'Sunucu: $version';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        border: Border.all(color: color.withValues(alpha: 0.6)),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Icon(
            ok ? Icons.check_circle_outline : Icons.warning_amber_rounded,
            color: color,
            size: 18,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(text, style: TextStyle(fontSize: 12, color: color)),
          ),
          if (!ok)
            IconButton(
              tooltip: tr('Tekrar dene'),
              onPressed: onRetry,
              icon: Icon(Icons.refresh_rounded, color: color, size: 18),
            ),
        ],
      ),
    );
  }
}
