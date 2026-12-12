import 'package:flutter/foundation.dart';
import 'package:image_picker/image_picker.dart';

import 'ai_api_service.dart';
import 'receipt_ocr_service.dart';

/// Fotoğraftan (kamera/galeri) abonelik bilgisi okur.
/// Önce sunucudaki OCR (Tesseract + ön/son işleme) denenir; sunucuya
/// ulaşılamazsa Android/iOS'ta cihaz üzerindeki ML Kit kullanılır.
class ReceiptScanner {
  ReceiptScanner._();

  static final _picker = ImagePicker();

  /// Web'de tarayıcı kamera yerine dosya/galeri seçicisi açar.
  static Future<XFile?> pick({required bool camera}) => _picker.pickImage(
    source: camera && !kIsWeb ? ImageSource.camera : ImageSource.gallery,
    imageQuality: 90,
    maxWidth: 2400,
  );

  static Future<ReceiptOcrResult> recognize(XFile file) async {
    try {
      final r = await AiApiService.instance.scanImage(
        await file.readAsBytes(),
        file.name,
      );
      return ReceiptOcrResult(
        text: r.text,
        serviceName: r.service,
        amount: r.amount,
        currency: normalizeCurrency(r.currency),
        transactionDate: r.date,
      );
    } catch (_) {
      final mobile =
          !kIsWeb &&
          (defaultTargetPlatform == TargetPlatform.android ||
              defaultTargetPlatform == TargetPlatform.iOS);
      if (!mobile) rethrow;
      final r = await ReceiptOcrService.instance.scanImage(file.path);
      return ReceiptOcrResult(
        text: r.text,
        serviceName: r.serviceName,
        amount: r.amount,
        currency: normalizeCurrency(r.currency),
        transactionDate: r.transactionDate,
      );
    }
  }

  /// Formdaki para birimi listesiyle (TRY, USD, EUR, GBP) uyumlu hale getirir.
  static String normalizeCurrency(String? value) {
    final v = (value ?? '').trim().toUpperCase();
    if (v == 'USD' || v == r'$') return 'USD';
    if (v == 'EUR' || v == '€') return 'EUR';
    if (v == 'GBP' || v == '£') return 'GBP';
    return 'TRY';
  }
}
