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
import '../../utils/format.dart';
import '../../widgets/app_components.dart';
import '../../widgets/service_brand_icon.dart';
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

  /// Kamera ile tek bir ekstre sayfası çek (mobil). Mevcut analiz akışını kullanır.
  Future<void> _scanWithCamera() async {
    setState(() => _error = null);
    try {
      final file = await _picker.pickImage(
        source: ImageSource.camera,
        imageQuality: 95,
      );
      if (file == null || !mounted) return;
      await _analyze([(await file.readAsBytes(), file.name)]);
    } catch (_) {
      _fail('Kamera açılamadı. Galeriden görsel ya da dosya seçmeyi dene.');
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
      // Dosya bazında sonuç: önceki yüklemelerin sonuçlarına eklenir. Daha önce
      // yüklenmiş dosya (aynı içerik) "daha önce yüklenmiş" olarak işaretlenir;
      // işlemleri sunucuda bir kez sayılır.
      final previousFiles = [
        for (final f in (_result?.raw['dosyalar'] ?? const []) as List)
          if (f is Map) Map<String, dynamic>.from(f),
      ];
      final seenIds = {
        for (final f in previousFiles)
          if (f['kaynak_id'] != null && f['durum'] == 'okundu') f['kaynak_id'],
      };
      final now = DateTime.now().toIso8601String();
      final freshFiles = [
        for (final g in (fresh.raw['gorseller'] ?? const []) as List)
          if (g is Map)
            {
              ...Map<String, dynamic>.from(g),
              'yuklenme': now,
              if (g['durum'] == 'okundu' && seenIds.contains(g['kaynak_id'])) ...{
                'durum': 'ayni_dosya',
                'hata': tr('Bu ekstre daha önce yüklenmiş; işlemleri tekrar sayılmadı.'),
              },
            },
      ];
      final readable = freshFiles.where((f) => f['durum'] == 'okundu').length;
      // Hiçbir dosya okunamadıysa önceki analiz korunur, neden gösterilir.
      final unread = [
        for (final g in freshFiles)
          if (g['durum'] != 'okundu' && g['durum'] != 'ayni_dosya')
            '${g['dosya']}: ${g['hata'] ?? tr('işlem bulunamadı')}',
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
      if (readable == 0 && previous != null) {
        // yeni dosyalardan işlem çıkmadı: eski sonucu koru, dosya sonuçlarını ekle
        result = AiStatementAnalysis.fromJson(
          Map<String, dynamic>.from(previous.raw),
          imageCount: previous.imageCount,
        );
      } else if (previous != null && previous.rawTransactions.isNotEmpty) {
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
        result.raw['dosyalar'] = [...previousFiles, ...freshFiles];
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
        _error = unread.isEmpty
            ? null
            : readable == 0
            ? '${tr('Seçilen dosyalardan işlem okunamadı')}: ${unread.join(' · ')}'
            : '${tr('Bazı dosyalar okunamadı')}: ${unread.join(' · ')}';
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
      '${c.merchant}: ${formatMoney(c.priceOld!, c.currency)} → ${formatMoney(c.priceNew!, c.currency)}'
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
            (_norm(t.merchant) == n || _norm(t.name) == n) &&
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
      formatMoney(v, currency == 'TL' ? 'TRY' : currency);

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Ekstre Yükle ve Analiz Et')),
    body: AppBackground(
      child: SafeArea(
        child: AppPage(
          maxWidth: 1200,
          child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
          children: [
            const SizedBox(height: 8),
            // Sunucu yalnızca sorun varsa gösterilir (sürüm/tarih bilgisi kullanıcıya gösterilmez)
            if (_serverChecked && (_server == null || _server == 'eski')) ...[
              _ServerBanner(version: _server, onRetry: _checkServer),
              const SizedBox(height: 14),
            ],
            Center(
              child: ConstrainedBox(
                // masaüstünde kartlar ekranın tamamına yayılmaz
                constraints: const BoxConstraints(maxWidth: 720),
                child: _UploadSection(
                  processing: _processing,
                  selectedCount: _selectedCount,
                  onPickFile: _pickFile,
                  onPickImages: _pickImages,
                  onCamera: _scanWithCamera,
                ),
              ),
            ),
            if (_result != null && !_processing) ...[
              const SizedBox(height: 10),
              Row(
                children: [
                  const Icon(Icons.info_outline_rounded, size: 20, color: AppColors.muted),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _merged
                          ? 'Yeni ekstre öncekilerle birleştirildi, analiz yenilendi.'
                          : 'Yüklediğin ekstreler kayıtlı; yeni dosyalar öncekilerle birleştirilir.',
                      style: AppText.caption.copyWith(color: AppColors.text),
                    ),
                  ),
                  TextButton(
                    onPressed: _clearSaved,
                    child: const Text('Temizle'),
                  ),
                ],
              ),
            ],
            if (_error != null) ...[
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: AppColors.dangerBg,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: AppColors.danger),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(Icons.error_outline_rounded, color: AppColors.danger),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        _error!,
                        style: const TextStyle(
                          color: AppColors.danger,
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            if (_result != null) ..._buildResult(_result!),
          ],
          ),
        ),
      ),
    ),
  );

  // ------------------------------------------------------------------ sonuç
  static const _bigValue = TextStyle(
    fontSize: 34,
    fontWeight: FontWeight.w800,
    color: AppColors.text,
    height: 1.15,
  );

  /// Sunucu özeti; eski backend göndermediyse cihazda hesaplanır (yalnızca TL işlemler).
  AiStatementSummary _summaryOf(AiStatementAnalysis r) {
    final s = r.summary;
    if (s != null) return s;
    double tl = 0, sub = 0;
    final unconverted = <String, double>{};
    final subNames = {for (final c in r.subscriptions) c.merchant.toLowerCase()};
    for (final t in r.transactions) {
      if (t.amount == null) continue;
      if (t.isForeign) {
        unconverted[t.currency] = (unconverted[t.currency] ?? 0) + t.amount!;
        continue;
      }
      tl += t.amount!;
      if (subNames.contains(t.merchant.toLowerCase())) sub += t.amount!;
    }
    return AiStatementSummary(
      totalTry: tl,
      statementCount: _groups(r).length,
      transactionCount: r.transactions.length,
      subscriptionCount: r.subscriptions.length,
      subscriptionTotalTry: sub,
      otherTotalTry: tl - sub,
      unconverted: unconverted,
      byCurrency: const {},
      duplicatesRemoved: 0,
    );
  }

  String _unconvertedText(Map<String, double> m) =>
      m.entries.map((e) => formatMoney(e.value, e.key)).join(' + ');

  List<Widget> _buildResult(AiStatementAnalysis r) {
    final f = r.forecast;
    final sum = _summaryOf(r);
    final maxTotal = [
      ...f.history.map((e) => e.total),
      ...f.forecast.map((e) => e.total),
    ].fold<double>(1, (a, b) => b > a ? b : a);
    final rateLine = sum.rates.isEmpty
        ? null
        : '${tr('Kur')}: ${sum.rateSource ?? 'TCMB'}'
              '${sum.rateDate == null ? '' : ' · ${formatShortDate(sum.rateDate!)}'} · '
              '${sum.rates.entries.map((e) => '1 ${e.key} = ${formatRate(e.value)} TL').join(' · ')}';
    final hasForeign =
        r.transactions.any((t) => t.isForeign) || sum.unconverted.isNotEmpty;
    return [
      const SizedBox(height: 22),
      const AppSectionHeader(title: 'Analiz Özeti'),
      const SizedBox(height: 12),
      AppResponsiveGrid(
        maxColumns: 3,
        minItemWidth: 250,
        spacing: 12,
        children: [
          AppStatCard(
            highlight: true,
            icon: Icons.account_balance_wallet_rounded,
            label: tr('Toplam ekstre harcaması'),
            value: _money(sum.totalTry, 'TRY'),
            subtitle: sum.unconverted.isNotEmpty
                ? '${tr('TL\'ye çevrilemeyen')}: ${_unconvertedText(sum.unconverted)}'
                : hasForeign
                ? tr('Dövizli işlemler TCMB kuruyla TL\'ye çevrildi')
                : null,
            valueStyle: _bigValue.copyWith(color: AppColors.onPrimary),
          ),
          AppStatCard(
            icon: Icons.description_outlined,
            label: tr('Analiz edilen ekstre sayısı'),
            value: '${sum.statementCount}',
            valueStyle: _bigValue,
          ),
          AppStatCard(
            icon: Icons.receipt_long_rounded,
            label: tr('Toplam işlem sayısı'),
            value: '${sum.transactionCount}',
            subtitle: sum.duplicatesRemoved > 0
                ? '${sum.duplicatesRemoved} ${tr('tekrarlanan işlem bir kez sayıldı')}'
                : null,
            valueStyle: _bigValue,
          ),
          AppStatCard(
            icon: Icons.subscriptions_rounded,
            label: tr('Tespit edilen abonelik sayısı'),
            value: '${sum.subscriptionCount}',
            valueStyle: _bigValue,
          ),
          AppStatCard(
            icon: Icons.autorenew_rounded,
            label: tr('Abonelik harcamaları toplamı'),
            value: _money(sum.subscriptionTotalTry, 'TRY'),
            valueStyle: _bigValue,
          ),
          AppStatCard(
            icon: Icons.shopping_bag_outlined,
            label: tr('Diğer harcamaların toplamı'),
            value: _money(sum.otherTotalTry, 'TRY'),
            valueStyle: _bigValue,
          ),
        ],
      ),
      if (sum.unconverted.isNotEmpty) ...[
        const SizedBox(height: 12),
        _Notice(
          icon: Icons.currency_exchange_rounded,
          color: AppColors.warning,
          background: AppColors.warningBg,
          text:
              '${tr('Döviz kuru alınamadı. Bu tutarlar yanlış hesaplanmasın diye TL toplamlarına katılmadı')}: '
              '${_unconvertedText(sum.unconverted)}. '
              '${tr('Backend internete bağlanınca TCMB kuru alınır ve analiz yenilenir.')}',
        ),
      ] else if (rateLine != null && hasForeign) ...[
        const SizedBox(height: 10),
        Text(rateLine, style: AppText.caption.copyWith(color: AppColors.text)),
      ],
      const SizedBox(height: 26),
      const AppSectionHeader(title: 'Tespit edilen abonelikler'),
      const SizedBox(height: 6),
      const Text(
        'Listene eklemek istediklerini "Ekle" ile onayla; ekleme ekranında bilgileri kontrol edip kaydedebilirsin.',
        style: AppText.body,
      ),
      const SizedBox(height: 12),
      if (r.subscriptions.isEmpty)
        const AppEmptyState(
          title: 'Ekstrede abonelik bulunamadı.',
          message: 'Daha fazla ay yüklersen tekrar eden ödemeler de bulunur.',
          icon: Icons.search_off_rounded,
        )
      else
        AppResponsiveGrid(
          maxColumns: 2,
          minItemWidth: 460,
          spacing: 12,
          children: [for (final s in r.subscriptions) _subscriptionCard(r, s)],
        ),
      if (f.history.isNotEmpty) ...[
        const SizedBox(height: 26),
        const AppSectionHeader(title: 'Aylık abonelik gideri ve tahmin'),
        const SizedBox(height: 6),
        Text(
          '${tr('Tahmin')}: ${tr(f.modelLabel)}'
          '${f.mape != null ? ' · ${tr('geriye dönük test hatası (MAPE)')} %${formatNumber(f.mape!, decimals: 1)}' : ''}'
          '${hasForeign ? ' · ${tr('dövizli tutarlar TCMB kuruyla TL\'ye çevrildi')}' : ''}',
          style: AppText.caption.copyWith(color: AppColors.text),
        ),
        const SizedBox(height: 10),
        AppCard(
          child: Column(
            children: [
              const Wrap(
                spacing: 16,
                runSpacing: 6,
                children: [
                  _LegendDot(color: AppColors.primary, label: 'Gerçekleşen'),
                  _LegendDot(color: AppColors.secondary, label: 'Tahmin (*)'),
                ],
              ),
              const SizedBox(height: 10),
              for (final m in f.history.length > 6
                  ? f.history.sublist(f.history.length - 6)
                  : f.history)
                _Bar(label: _monthLabel(m.month), value: m.total, max: maxTotal, forecast: false),
              for (final m in f.forecast)
                _Bar(label: _monthLabel(m.month), value: m.total, max: maxTotal, forecast: true),
              const SizedBox(height: 8),
              const Text(
                '* Tahminler kesin ödeme tutarı değildir; yüklenen ekstrelerdeki geçmiş ödemelere ve tespit edilen aboneliklere dayanır.',
                style: AppText.caption,
              ),
            ],
          ),
        ),
      ],
      const SizedBox(height: 14),
      ..._transactionGroups(r),
    ];
  }

  /// "2026-01" -> "Oca 2026"
  static String _monthLabel(String ym) {
    final p = ym.split('-');
    if (p.length != 2) return ym;
    final m = int.tryParse(p[1]);
    return m == null ? ym : '${shortMonth(m)} ${p[0]}';
  }

  Widget _subscriptionCard(AiStatementAnalysis r, AiSubscriptionCandidate s) {
    final added = _alreadyAdded(s);
    final details = [
      tr(s.period),
      s.newSubscription
          ? tr('yeni abonelik olabilir')
          : s.singlePayment
          ? tr('tek ekstrede görüldü')
          : '${s.occurrences} ${tr('ödeme')}',
      if (s.lastDate != null) '${tr('son ödeme')} ${formatShortDate(s.lastDate!)}',
    ].join(' · ');
    return AppCard(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ServiceBrandIcon(serviceName: s.merchant, size: 52),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(s.merchant, style: AppText.itemName),
                    const SizedBox(height: 4),
                    Text(details, style: AppText.body.copyWith(color: AppColors.muted)),
                    if (s.card != null && r.cards.length > 1)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Row(
                          children: [
                            const Icon(Icons.credit_card_rounded, size: 18, color: AppColors.muted),
                            const SizedBox(width: 6),
                            Expanded(child: Text(s.card!, style: AppText.caption)),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          _AmountBlock(
            amount: s.lastAmount,
            currency: s.currency,
            tryAmount: s.lastAmountTry,
            rate: s.rate,
            rateDate: s.rateDate,
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              const AppStatusChip(
                label: 'Abonelik',
                color: AppColors.lavender,
                background: AppColors.surfaceAlt,
                icon: Icons.autorenew_rounded,
              ),
              if (s.singlePayment && !added)
                const AppStatusChip(
                  label: 'Onayın bekleniyor',
                  color: AppColors.warning,
                  background: AppColors.warningBg,
                  icon: Icons.help_outline_rounded,
                ),
              if (s.priceChangeText != null || s.priceChanged)
                AppStatusChip(
                  label: s.priceChangeText != null
                      ? '${tr('Fiyat')}: ${s.priceChangeText}'
                      : tr('Fiyat değişmiş'),
                  color: AppColors.danger,
                  background: AppColors.dangerBg,
                  icon: Icons.trending_up_rounded,
                ),
              if (!s.active)
                const AppStatusChip(
                  label: 'İptal edilmiş olabilir',
                  color: AppColors.muted,
                  background: Color(0xFFEDEBF2),
                  icon: Icons.history_toggle_off_rounded,
                ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(5),
                  child: LinearProgressIndicator(
                    value: s.confidence,
                    minHeight: 8,
                    backgroundColor: AppColors.surfaceAlt,
                    color: AppColors.primary,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Text(
                '${tr('Güven')} %${(s.confidence * 100).round()}',
                style: AppText.body.copyWith(fontWeight: FontWeight.w600),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Align(
            alignment: Alignment.centerRight,
            child: added
                ? const AppStatusChip(
                    label: 'Listende',
                    color: AppColors.success,
                    background: AppColors.successBg,
                    icon: Icons.check_circle_rounded,
                  )
                : FilledButton.icon(
                    onPressed: () => _addSubscription(s),
                    icon: const Icon(Icons.add_rounded),
                    label: const Text('Ekle'),
                  ),
          ),
        ],
      ),
    );
  }

  static const _groupColors = [
    Color(0xFF7C3AED),
    Color(0xFF0F766E),
    Color(0xFFC2410C),
    Color(0xFF0369A1),
    Color(0xFFBE185D),
  ];

  static const _monthNames = [
    'Ocak', 'Şubat', 'Mart', 'Nisan', 'Mayıs', 'Haziran',
    'Temmuz', 'Ağustos', 'Eylül', 'Ekim', 'Kasım', 'Aralık',
  ];

  String _date(DateTime? d) => d == null ? '-' : formatShortDate(d);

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
      items.first.card ?? '${tr('Ekstre')} ${index + 1}';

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
    return '${tr(_monthNames[best.$2 - 1])} ${best.$1}';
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
    final serverMarks = r.summary != null;
    bool isSub(AiTransaction t) => serverMarks
        ? t.isSubscription
        : (t.knownSubscription || subMerchants.contains(t.merchant.toLowerCase()));
    final keys = [for (final g in groups) g.$1];
    final filter = keys.contains(_groupFilter) ? _groupFilter : null;
    final total = r.transactions.length;

    return [
      const SizedBox(height: 18),
      AppSectionHeader(
        title: '${tr('Okunan işlemler')} ($total)',
        subtitle: '${groups.length} ${tr('ekstre')}',
      ),
      if (groups.length > 1) ...[
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            ChoiceChip(
              label: Text('${tr('Tümü')} ($total)'),
              selected: filter == null,
              onSelected: (_) => setState(() => _groupFilter = null),
            ),
            for (var i = 0; i < groups.length; i++)
              ChoiceChip(
                avatar: Icon(
                  Icons.credit_card_rounded,
                  size: 18,
                  color: _groupColors[i % _groupColors.length],
                ),
                label: Text(
                  '${_groupTitle(groups[i].$1, groups[i].$2, i)} · ${_groupPeriod(groups[i].$2)} (${groups[i].$2.length})',
                ),
                selected: filter == groups[i].$1,
                onSelected: (_) => setState(() => _groupFilter = groups[i].$1),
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
        if (isSub(t)) t.name.toLowerCase(),
    }.length;
    // Grup toplamı TL: dövizliler TL karşılığıyla; kuru olmayan döviz ayrıca yazılır.
    double tl = 0;
    final unconverted = <String, double>{};
    for (final t in items) {
      if (t.amount == null) continue;
      if (!t.isForeign) {
        tl += t.amount!;
      } else if (t.tryAmount != null) {
        tl += t.tryAmount!;
      } else {
        unconverted[t.currency] = (unconverted[t.currency] ?? 0) + t.amount!;
      }
    }
    final source = items.first.card == null ? items.first.source : null;
    final subtitle = [
      '${items.length} ${tr('işlem')}',
      if (subCount > 0) '$subCount ${tr('abonelik')}',
      if (source != null) source,
      if (unconverted.isNotEmpty) '+ ${_unconvertedText(unconverted)}',
    ].join(' · ');

    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      // Not: Flutter, kenar renkleri farklıyken köşe yuvarlatmayı çizemez (hata verir ve
      // kart boş görünür). Bu yüzden dış kutu tek renk kenarlı + yuvarlak, renkli şerit
      // içteki köşesiz kutuda.
      child: Container(
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: AppColors.border),
        ),
        child: Container(
          decoration: BoxDecoration(
            border: Border(left: BorderSide(color: color, width: 6)),
          ),
          child: Theme(
          data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
          child: ExpansionTile(
            key: PageStorageKey('ekstre-$key-$expanded'),
            initiallyExpanded: expanded,
            tilePadding: const EdgeInsets.fromLTRB(16, 8, 12, 8),
            leading: Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                color: color.withValues(alpha: .14),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(Icons.credit_card_rounded, color: color, size: 28),
            ),
            title: Text(
              title,
              style: const TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w800,
                color: AppColors.text,
              ),
            ),
            subtitle: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (period.isNotEmpty)
                  Text(
                    period,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      color: AppColors.text,
                    ),
                  ),
                Text(subtitle, style: AppText.body.copyWith(color: AppColors.muted)),
              ],
            ),
            trailing: Text(
              _money(tl, 'TRY'),
              style: AppText.amount.copyWith(fontSize: 21),
            ),
            childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
            children: [
              LayoutBuilder(
                // Tablo yalnızca sütunlar sığıyorsa: yazı büyütüldüyse daha geniş ekran gerekir
                builder: (context, c) =>
                    c.maxWidth >= 860 * MediaQuery.textScalerOf(context).scale(1)
                    ? _TransactionTable(items: items, isSub: isSub)
                    : Column(
                        children: [
                          for (var i = 0; i < items.length; i++) ...[
                            if (i > 0) const Divider(height: 1, color: AppColors.border),
                            _TransactionRow(transaction: items[i], subscription: isSub(items[i])),
                          ],
                        ],
                      ),
              ),
            ],
          ),
        ),
        ),
      ),
    );
  }
}

/// İşlemin kategorisi (ad + ikon). Abonelikte hizmet türü, diğerlerinde işyeri türü.
(String, IconData) _categoryOf(AiTransaction t, bool subscription) {
  final n = t.name.toLowerCase();
  bool any(List<String> keys) => keys.any(n.contains);
  if (subscription || t.knownSubscription) {
    if (any(['spotify', 'music', 'müzik'])) return ('Müzik', Icons.music_note_rounded);
    if (any(['icloud', 'google one', 'dropbox', 'apple servis'])) {
      return ('Bulut / Dijital', Icons.cloud_outlined);
    }
    if (any(['adobe', 'microsoft', 'chatgpt', 'notion', 'medium'])) {
      return ('Yazılım', Icons.laptop_mac_rounded);
    }
    if (any(['spor', 'gym', 'fitlife'])) return ('Spor', Icons.fitness_center_rounded);
    if (any(['amazon'])) return ('Alışveriş', Icons.shopping_bag_outlined);
    return ('Video / Dizi', Icons.movie_outlined);
  }
  if (any(['migros', 'a101', 'bim', 'sok', 'carrefour', 'market'])) {
    return ('Market', Icons.local_grocery_store_outlined);
  }
  if (any(['shell', 'opet', 'petrol', 'bp ', 'total'])) {
    return ('Akaryakıt', Icons.local_gas_station_outlined);
  }
  if (any(['starbucks', 'kahve', 'burger', 'yemeksepeti', 'getir', 'restoran', 'cafe'])) {
    return ('Yeme-İçme', Icons.restaurant_outlined);
  }
  if (any(['trendyol', 'hepsiburada', 'ikea', 'mediamarkt', 'waikiki', 'boyner', 'decathlon', 'd&r'])) {
    return ('Alışveriş', Icons.shopping_bag_outlined);
  }
  if (any(['eczane'])) return ('Sağlık', Icons.local_pharmacy_outlined);
  if (any(['bitaksi', 'marti', 'istanbulkart', 'taksi'])) {
    return ('Ulaşım', Icons.directions_bus_outlined);
  }
  if (any(['sinema'])) return ('Eğlence', Icons.theaters_outlined);
  return ('Diğer', Icons.receipt_outlined);
}

/// Web / geniş ekran: Tarih | Firma | Kategori | Abonelik Durumu | Tutar | Para Birimi
class _TransactionTable extends StatelessWidget {
  const _TransactionTable({required this.items, required this.isSub});
  final List<AiTransaction> items;
  final bool Function(AiTransaction) isSub;

  static const _head = TextStyle(
    fontSize: 15,
    fontWeight: FontWeight.w800,
    color: AppColors.muted,
    letterSpacing: .2,
  );

  @override
  Widget build(BuildContext context) {
    Widget cell(Widget child, {int flex = 1, bool end = false, bool shrink = false}) => Expanded(
      flex: flex,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Align(
          alignment: end ? Alignment.centerRight : Alignment.centerLeft,
          // sabit içerikli hücre (tarih, etiket, tutar) dar sütunda taşmasın: gerekirse küçülür
          child: shrink
              ? FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: end ? Alignment.centerRight : Alignment.centerLeft,
                  child: child,
                )
              : child,
        ),
      ),
    );
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 4, 8, 10),
          child: Row(
            children: [
              cell(const Text('Tarih', style: _head), flex: 3),
              cell(const Text('Firma', style: _head), flex: 6),
              cell(const Text('Kategori', style: _head), flex: 4),
              cell(const Text('Abonelik Durumu', style: _head), flex: 4),
              cell(const Text('Tutar', style: _head), flex: 5, end: true),
              cell(const Text('Para Birimi', style: _head), flex: 3, end: true),
            ],
          ),
        ),
        const Divider(height: 1, color: AppColors.border),
        for (var i = 0; i < items.length; i++) ...[
          if (i > 0) const Divider(height: 1, color: AppColors.border),
          Builder(
            builder: (context) {
              final t = items[i];
              final sub = isSub(t);
              final (cat, icon) = _categoryOf(t, sub);
              return Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
                child: Row(
                  children: [
                    cell(
                      Text(
                        t.date == null ? '-' : formatShortDate(t.date!),
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w500,
                          color: AppColors.text,
                        ),
                      ),
                      flex: 3,
                      shrink: true,
                    ),
                    cell(
                      Row(
                        children: [
                          ServiceBrandIcon(
                            serviceName: t.name,
                            size: 36,
                            category: sub ? null : 'alışveriş',
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              t.name,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: AppText.itemName.copyWith(fontSize: 17),
                            ),
                          ),
                        ],
                      ),
                      flex: 6,
                    ),
                    cell(
                      Row(
                        children: [
                          Icon(icon, size: 20, color: AppColors.muted),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(cat, style: AppText.body.copyWith(color: AppColors.text)),
                          ),
                        ],
                      ),
                      flex: 4,
                    ),
                    cell(
                      sub
                          ? const AppStatusChip(
                              label: 'Abonelik',
                              color: AppColors.lavender,
                              background: AppColors.surfaceAlt,
                            )
                          : Text(tr('Tek seferlik'), style: AppText.body.copyWith(color: AppColors.muted)),
                      flex: 4,
                      shrink: true,
                    ),
                    cell(
                      Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            t.amount == null ? '-' : formatNumber(t.amount!, decimals: 2),
                            style: AppText.amount.copyWith(fontSize: 21),
                          ),
                          if (t.isForeign)
                            Text(
                              t.tryAmount == null
                                  ? tr('TL karşılığı yok (kur alınamadı)')
                                  : '≈ ${formatMoney(t.tryAmount!, 'TRY')}',
                              style: AppText.caption.copyWith(color: AppColors.text),
                            ),
                        ],
                      ),
                      flex: 5,
                      end: true,
                      shrink: true,
                    ),
                    cell(
                      Text(
                        t.isForeign ? t.currency : 'TL',
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: AppColors.text,
                        ),
                      ),
                      flex: 3,
                      end: true,
                      shrink: true,
                    ),
                  ],
                ),
              );
            },
          ),
        ],
      ],
    );
  }
}

/// Mobil işlem kartı: logo/kategori ikonu, ad (17–18), tarih + kategori (15–16),
/// tutar (21, kalın); dövizli işlemde TL karşılığı altında.
class _TransactionRow extends StatelessWidget {
  const _TransactionRow({required this.transaction, required this.subscription});
  final AiTransaction transaction;
  final bool subscription;

  @override
  Widget build(BuildContext context) {
    final t = transaction;
    final (cat, icon) = _categoryOf(t, subscription);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ServiceBrandIcon(
            serviceName: t.name,
            size: 44,
            category: subscription ? null : 'alışveriş',
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  t.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: AppText.itemName,
                ),
                const SizedBox(height: 4),
                Wrap(
                  spacing: 10,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      t.date == null ? '-' : formatShortDate(t.date!),
                      style: const TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w500,
                        color: AppColors.text,
                      ),
                    ),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(icon, size: 18, color: AppColors.muted),
                        const SizedBox(width: 4),
                        Text(cat, style: AppText.caption.copyWith(fontSize: 15)),
                      ],
                    ),
                    if (subscription)
                      const AppStatusChip(
                        label: 'Abonelik',
                        color: AppColors.lavender,
                        background: AppColors.surfaceAlt,
                      ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                t.amount == null ? '-' : formatMoney(t.amount!, t.currency),
                style: AppText.amount.copyWith(fontSize: 21),
              ),
              if (t.isForeign)
                Text(
                  t.tryAmount == null ? tr('TL karşılığı yok') : '≈ ${formatMoney(t.tryAmount!, 'TRY')}',
                  style: AppText.caption.copyWith(color: AppColors.text),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Dövizli tutar: orijinal tutar büyük; altında TL karşılığı, kur ve kur tarihi.
class _AmountBlock extends StatelessWidget {
  const _AmountBlock({
    required this.amount,
    required this.currency,
    this.tryAmount,
    this.rate,
    this.rateDate,
  });
  final double amount;
  final String currency;
  final double? tryAmount, rate;
  final DateTime? rateDate;

  @override
  Widget build(BuildContext context) {
    final foreign = currency != 'TRY' && currency != 'TL';
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surfaceAlt.withValues(alpha: .55),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            foreign ? tr('Orijinal tutar') : tr('Son ödeme'),
            style: AppText.caption.copyWith(color: AppColors.text),
          ),
          Text(formatMoney(amount, currency), style: AppText.amount.copyWith(fontSize: 24)),
          if (foreign) ...[
            const SizedBox(height: 6),
            if (tryAmount != null && rate != null) ...[
              Text(
                '${tr('TL karşılığı')}: ${formatMoney(tryAmount!, 'TRY')}',
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  color: AppColors.text,
                ),
              ),
              Text(
                '${tr('Kur')}: 1 $currency = ${formatRate(rate!)} TL'
                '${rateDate == null ? '' : ' · ${formatShortDate(rateDate!)} (TCMB)'}',
                style: AppText.caption.copyWith(color: AppColors.text),
              ),
            ] else
              Text(
                tr('TL karşılığı hesaplanamadı: döviz kuru alınamadı.'),
                style: const TextStyle(
                  fontSize: 15.5,
                  fontWeight: FontWeight.w600,
                  color: AppColors.warning,
                ),
              ),
          ],
        ],
      ),
    );
  }
}

class _Notice extends StatelessWidget {
  const _Notice({
    required this.icon,
    required this.color,
    required this.background,
    required this.text,
  });
  final IconData icon;
  final Color color, background;
  final String text;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: background,
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: color.withValues(alpha: .6)),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, color: color),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            text,
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: color),
          ),
        ),
      ],
    ),
  );
}

class _LegendDot extends StatelessWidget {
  const _LegendDot({required this.color, required this.label});
  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: 14,
        height: 14,
        decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(4)),
      ),
      const SizedBox(width: 6),
      Text(label, style: AppText.caption.copyWith(color: AppColors.text)),
    ],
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
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: Row(
      children: [
        SizedBox(
          width: 86,
          child: Text(
            label,
            style: TextStyle(
              fontSize: 15,
              color: AppColors.text,
              fontWeight: forecast ? FontWeight.w800 : FontWeight.w500,
            ),
          ),
        ),
        Expanded(
          child: LayoutBuilder(
            builder: (context, c) => Align(
              alignment: Alignment.centerLeft,
              child: Container(
                height: 20,
                width: c.maxWidth * (max == 0 ? 0 : value / max),
                decoration: BoxDecoration(
                  color: forecast ? AppColors.secondary : AppColors.primary,
                  borderRadius: BorderRadius.circular(6),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 10),
        SizedBox(
          width: 130,
          child: Text(
            '${formatMoney(value, 'TRY', decimals: 0)}${forecast ? ' *' : ''}',
            textAlign: TextAlign.right,
            style: const TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w800,
              color: AppColors.text,
            ),
          ),
        ),
      ],
    ),
  );
}

/// Ekstre ekranının üstünde: hangi backend'e bağlı olunduğu.
/// Ekstre yükleme bölümü: üstte dosya seçme kartı, altta galeri ve kamera kartları.
/// Yalnızca görünüm; dosya seçme/analiz işlemleri ekranın mevcut fonksiyonlarına bağlıdır.
class _UploadSection extends StatelessWidget {
  const _UploadSection({
    required this.processing,
    required this.selectedCount,
    required this.onPickFile,
    required this.onPickImages,
    required this.onCamera,
  });

  final bool processing;
  final int selectedCount;
  final VoidCallback onPickFile;
  final VoidCallback onPickImages;
  final VoidCallback onCamera;

  static const _title = TextStyle(
    fontSize: 23,
    fontWeight: FontWeight.w700,
    color: AppColors.text,
    height: 1.25,
  );
  static const _desc = TextStyle(
    fontSize: 16,
    fontWeight: FontWeight.w400,
    color: AppColors.muted,
    height: 1.4,
  );

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Container(
        padding: const EdgeInsets.fromLTRB(24, 28, 24, 24),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: AppColors.border),
          boxShadow: [
            BoxShadow(
              color: AppColors.primary.withValues(alpha: .06),
              blurRadius: 18,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: Column(
          children: [
            Container(
              width: 80,
              height: 80,
              decoration: const BoxDecoration(
                color: AppColors.surfaceAlt,
                shape: BoxShape.circle,
              ),
              alignment: Alignment.center,
              child: processing
                  ? const SizedBox(
                      width: 36,
                      height: 36,
                      child: CircularProgressIndicator(
                        strokeWidth: 3.5,
                        color: AppColors.primary,
                      ),
                    )
                  : const Icon(
                      Icons.cloud_upload_outlined,
                      size: 40,
                      color: AppColors.primary,
                    ),
            ),
            const SizedBox(height: 18),
            Text(
              processing
                  ? '$selectedCount ${tr('dosya analiz ediliyor…')}'
                  : 'Banka ekstreni yükle',
              textAlign: TextAlign.center,
              style: _title,
            ),
            const SizedBox(height: 8),
            // Sürükle-bırak bu uygulamada desteklenmediği için yalnızca seçme anlatılır.
            Text(
              processing
                  ? 'Bu birkaç saniye sürebilir.'
                  : 'Ekstre dosyanı cihazından seç.',
              textAlign: TextAlign.center,
              style: _desc,
            ),
            const SizedBox(height: 22),
            SizedBox(
              width: double.infinity,
              height: 58,
              child: FilledButton.icon(
                onPressed: processing ? null : onPickFile,
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  foregroundColor: AppColors.onPrimary,
                  disabledBackgroundColor: AppColors.primary.withValues(alpha: .45),
                  disabledForegroundColor: AppColors.onPrimary,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                  textStyle: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                icon: const Icon(Icons.folder_open_rounded, size: 24),
                label: Text(processing ? 'Analiz ediliyor…' : 'Dosya Seç'),
              ),
            ),
            const SizedBox(height: 14),
            const Text(
              'PDF, CSV, JPG ve PNG',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w600,
                color: AppColors.muted,
              ),
            ),
          ],
        ),
      ),
      const SizedBox(height: 14),
      IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: _UploadOptionCard(
                icon: Icons.photo_library_outlined,
                title: 'Galeriden Ekle',
                subtitle: 'Ekstre fotoğrafını seç',
                onTap: processing ? null : onPickImages,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: _UploadOptionCard(
                icon: Icons.photo_camera_outlined,
                title: 'Kamera ile Tara',
                subtitle: 'Belgenin fotoğrafını çek',
                onTap: processing ? null : onCamera,
              ),
            ),
          ],
        ),
      ),
    ],
  );
}

/// Alttaki eşit boyutlu seçenek kartı (galeri / kamera).
class _UploadOptionCard extends StatelessWidget {
  const _UploadOptionCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    enabled: onTap != null,
    label: title,
    child: Material(
      color: AppColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: const BorderSide(color: AppColors.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Opacity(
          opacity: onTap == null ? .5 : 1,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 20),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Container(
                  width: 56,
                  height: 56,
                  decoration: BoxDecoration(
                    color: AppColors.surfaceAlt,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  alignment: Alignment.center,
                  child: Icon(icon, size: 30, color: AppColors.primary),
                ),
                const SizedBox(height: 12),
                Text(
                  title,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 19,
                    fontWeight: FontWeight.w600,
                    color: AppColors.text,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  subtitle,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 16,
                    color: AppColors.muted,
                    height: 1.35,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

class _ServerBanner extends StatelessWidget {
  const _ServerBanner({required this.version, required this.onRetry});
  final String? version;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final ok = version != null && version != 'eski';
    final color = ok ? AppColors.success : AppColors.danger;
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
            child: Text(text, style: TextStyle(fontSize: 14.5, color: color)),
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
