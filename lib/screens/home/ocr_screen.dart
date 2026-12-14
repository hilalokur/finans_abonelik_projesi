// ignore_for_file: curly_braces_in_flow_control_structures

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart' hide Text;
import 'package:image_picker/image_picker.dart';

import '../../services/ai_api_service.dart';
import '../../services/receipt_ocr_service.dart';
import '../../theme/app_theme.dart';
import '../../widgets/app_background.dart';
import '../../widgets/app_components.dart';
import 'add_subscription_screen.dart';
import 'ai_statement_screen.dart';
import '../../l10n/text.dart';
import '../../l10n/app_language.dart';
import '../../utils/format.dart';

enum _ImageChoice { camera, gallery, files }

class OcrScreen extends StatefulWidget {
  const OcrScreen({super.key});

  @override
  State<OcrScreen> createState() => _OcrScreenState();
}

class _OcrScreenState extends State<OcrScreen> {
  final _picker = ImagePicker();
  final _serviceController = TextEditingController();
  final _amountController = TextEditingController();
  ReceiptOcrResult? _result;
  DateTime? _transactionDate;
  bool _processing = false;
  String? _errorMessage;

  @override
  void dispose() {
    _serviceController.dispose();
    _amountController.dispose();
    super.dispose();
  }

  Future<void> _chooseImage() async {
    try {
      final choice = await showModalBottomSheet<_ImageChoice>(
        context: context,
        backgroundColor: AppColors.surfaceSolid,
        showDragHandle: true,
        builder: (context) => SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: Icon(
                  Icons.camera_alt_outlined,
                  color: AppColors.primaryLight,
                ),
                title: const Text('Kamerayla çek'),
                onTap: () => Navigator.pop(context, _ImageChoice.camera),
              ),
              ListTile(
                leading: Icon(
                  Icons.photo_library_outlined,
                  color: AppColors.primaryLight,
                ),
                title: const Text('Galeriden seç'),
                onTap: () => Navigator.pop(context, _ImageChoice.gallery),
              ),
              ListTile(
                leading: Icon(
                  Icons.folder_open_rounded,
                  color: AppColors.primaryLight,
                ),
                title: const Text('Dosyalardan seç'),
                onTap: () => Navigator.pop(context, _ImageChoice.files),
              ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      );
      if (choice == null || !mounted) return;
      if (choice == _ImageChoice.files && !kIsWeb) {
        final picked = await FilePicker.pickFiles(
          type: FileType.custom,
          allowedExtensions: const ['png', 'jpg', 'jpeg'],
        );
        if (picked.isEmpty || picked.first.path == null) {
          return;
        }
        await _scan(XFile(picked.first.path!));
        return;
      }
      // Web'de dosya yolu olmadığı için dosya seçimi de galeri seçicisiyle yapılır.
      final image = await _picker.pickImage(
        source: choice == _ImageChoice.camera && !kIsWeb
            ? ImageSource.camera
            : ImageSource.gallery,
        imageQuality: 90,
      );
      if (image != null) await _scan(image);
    } catch (_) {
      if (!mounted) return;
      setState(() => _errorMessage = 'Kamera veya görsel seçici açılamadı.');
    }
  }

  /// Önce sunucudaki OCR (Tesseract + ön/son işleme) denenir; sunucuya ulaşılamazsa
  /// Android/iOS'ta cihaz üzerindeki ML Kit yedek olarak kullanılır.
  Future<ReceiptOcrResult> _recognize(XFile file) async {
    try {
      final r = await AiApiService.instance.scanImage(
        await file.readAsBytes(),
        file.name,
      );
      return ReceiptOcrResult(
        text: r.text,
        serviceName: r.service,
        amount: r.amount,
        currency: r.currency,
        transactionDate: r.date,
      );
    } catch (_) {
      final mobile =
          !kIsWeb &&
          (defaultTargetPlatform == TargetPlatform.android ||
              defaultTargetPlatform == TargetPlatform.iOS);
      if (mobile) return ReceiptOcrService.instance.scanImage(file.path);
      rethrow;
    }
  }

  Future<void> _scan(XFile file) async {
    setState(() {
      _processing = true;
      _errorMessage = null;
      _result = null;
    });
    try {
      final result = await _recognize(file);
      if (!mounted) return;
      _serviceController.text = result.serviceName ?? '';
      _amountController.text = result.amount?.toStringAsFixed(2) ?? '';
      setState(() {
        _result = result;
        _transactionDate = result.transactionDate;
        _processing = false;
        if (result.text.trim().isEmpty) {
          _errorMessage =
              'Görselden metin okunamadı. Daha net bir fotoğraf deneyebilirsin.';
        }
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _processing = false;
        _errorMessage = kIsWeb
            ? 'Belge okunamadı. Web sürümünde OCR için AI sunucusunun çalışıyor olması gerekir (${AiApiService.baseUrl}).'
            : 'Belge okunamadı. Görsel biçimini ve netliğini kontrol et.';
      });
    }
  }

  Future<void> _reviewAndContinue() async {
    final result = _result;
    if (result == null) return;
    final amount = double.tryParse(
      _amountController.text.trim().replaceAll(',', '.'),
    );
    final serviceName = _serviceController.text.trim();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Bilgileri kontrol et'),
        content: Text(
          'Servis: ${serviceName.isEmpty ? 'Tespit edilmedi' : serviceName}\nTutar: ${amount == null ? 'Tespit edilmedi' : formatMoney(amount, result.currency)}\nİşlem tarihi: ${_formatDate(_transactionDate) ?? 'Tespit edilmedi'}\n\nBu bilgiler abonelik formuna aktarılacak. Kaydetmeden önce düzenleyebilirsin.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Geri dön'),
          ),
          AppGradientButton(
            width: 140,
            height: 42,
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Formu aç'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final renewalDate =
        _transactionDate != null && _transactionDate!.isAfter(DateTime.now())
        ? _transactionDate!
        : DateTime.now().add(const Duration(days: 30));
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => AddSubscriptionScreen(
          initialServiceName: serviceName.isEmpty ? null : serviceName,
          initialAmount: amount,
          initialCurrency: result.currency,
          initialRenewalDate: renewalDate,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('OCR / Belge Tara')),
    body: AppBackground(
      child: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 28),
          children: [
            const Text(
              'Belgeden abonelik bilgisi çıkar',
              style: TextStyle(fontSize: 25, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 7),
            const Text(
              'Tek bir aboneliği eklemek için faturasını, bütün aboneliklerini bulmak için ekstreni yükle.',
              style: TextStyle(color: AppColors.muted),
            ),
            const SizedBox(height: 20),
            AppCard(
              padding: const EdgeInsets.all(20),
              radius: 26,
              child: Column(
                children: [
                  Container(
                    width: 68,
                    height: 68,
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: [AppColors.primary, AppColors.primaryLight],
                      ),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: const Icon(
                      Icons.document_scanner_rounded,
                      color: Colors.white,
                      size: 31,
                    ),
                  ),
                  const SizedBox(height: 14),
                  const Text(
                    'Tek abonelik ekle',
                    style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 7),
                  const Text(
                    'Bir faturanın ya da ödeme e-postasının fotoğrafı. Servis, tutar ve tarih '
                    'okunur, abonelik formu dolu açılır. (PNG, JPG)',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: AppColors.muted),
                  ),
                  const SizedBox(height: 18),
                  AppGradientButton(
                    onPressed: _processing ? null : _chooseImage,
                    isLoading: _processing,
                    child: const Text(
                      'Belge Seç / Fotoğraf Çek',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            AppCard(
              padding: const EdgeInsets.all(20),
              radius: 26,
              child: Column(
                children: [
                  Icon(Icons.receipt_long_rounded, size: 40, color: AppColors.primaryLight),
                  const SizedBox(height: 12),
                  const Text(
                    'Ekstreden tüm abonelikleri bul (AI)',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 7),
                  const Text(
                    'Kredi kartı ekstresinin ekran görüntüsü, bankanın PDF ekstresi ya da '
                    'hesap hareketleri dosyası (CSV). Tekrar eden ödemeler bulunur, '
                    'gelecek ay tahmin edilir.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: AppColors.muted),
                  ),
                  const SizedBox(height: 16),
                  AppSecondaryButton(
                    onPressed: () => Navigator.push(
                      context,
                      MaterialPageRoute(builder: (_) => const AiStatementScreen()),
                    ),
                    child: const Text('Ekstre yükle (görsel / PDF / CSV)'),
                  ),
                ],
              ),
            ),
            if (_errorMessage != null) ...[
              const SizedBox(height: 14),
              AppCard(
                child: Text(
                  _errorMessage!,
                  style: const TextStyle(color: AppColors.lavender),
                ),
              ),
            ],
            if (_result != null) ...[
              const SizedBox(height: 20),
              const Text(
                'Bulunan bilgiler',
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 10),
              AppCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    TextField(
                      controller: _serviceController,
                      textCapitalization: TextCapitalization.words,
                      decoration: InputDecoration(
                        labelText: tr('Servis adı'),
                        prefixIcon: Icon(Icons.subscriptions_outlined),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _amountController,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: InputDecoration(
                        labelText: 'Tutar (${_result!.currency})',
                        prefixIcon: const Icon(Icons.payments_outlined),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Icon(
                          Icons.event_outlined,
                          size: 19,
                          color: AppColors.primaryLight,
                        ),
                        const SizedBox(width: 8),
                        Text(
                          'İşlem tarihi: ${_formatDate(_transactionDate) ?? 'Bulunamadı'}',
                          style: const TextStyle(color: AppColors.muted),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    AppGradientButton(
                      onPressed: _reviewAndContinue,
                      child: const Text('Bilgileri Onayla ve Forma Aktar'),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              AppCard(
                child: ExpansionTile(
                  tilePadding: EdgeInsets.zero,
                  title: const Text('Tanınan metni göster'),
                  children: [
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: Text(
                          _result!.text,
                          style: const TextStyle(color: AppColors.muted),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    ),
  );

  String? _formatDate(DateTime? date) => date == null
      ? null
      : '${date.day.toString().padLeft(2, '0')}.${date.month.toString().padLeft(2, '0')}.${date.year}';
}
