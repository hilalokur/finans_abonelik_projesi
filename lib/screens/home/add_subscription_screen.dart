// ignore_for_file: curly_braces_in_flow_control_structures
import 'package:flutter/material.dart' hide Text;

import '../../models/subscription.dart';
import '../../services/notification_service.dart';
import '../../services/category_service.dart';
import '../../services/receipt_scanner.dart';
import '../../services/subscription_service.dart';
import '../../theme/app_theme.dart';
import '../../widgets/app_background.dart';
import '../../widgets/app_components.dart';
import '../../widgets/subscription_service_picker.dart';
import '../../l10n/text.dart';
import '../../l10n/app_language.dart';

class AddSubscriptionScreen extends StatefulWidget {
  const AddSubscriptionScreen({
    super.key,
    this.initialServiceName,
    this.initialAmount,
    this.initialCurrency,
    this.initialRenewalDate,
    this.initialDescription,
  });

  final String? initialServiceName;
  final double? initialAmount;
  final String? initialCurrency;
  final DateTime? initialRenewalDate;
  final String? initialDescription;

  @override
  State<AddSubscriptionScreen> createState() => _AddSubscriptionScreenState();
}

class _AddSubscriptionScreenState extends State<AddSubscriptionScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _amountController = TextEditingController();
  final _serviceController = TextEditingController();
  final _descriptionController = TextEditingController();
  SubscriptionCategory _category = SubscriptionCategory.entertainment;
  String _currency = 'TRY';
  String _billingCycle = 'Aylık';
  DateTime _nextBillingDate = DateTime.now().add(const Duration(days: 15));
  DateTime? _trialEndDate;
  List<String> _userCategories = const [
    'Video',
    'Müzik',
    'Oyun',
    'Eğitim',
    'Alışveriş',
    'Bulut Depolama',
    'Diğer',
  ];
  String _categoryName = 'Video';
  bool _scanning = false;

  @override
  void initState() {
    super.initState();
    CategoryService.instance.load().then((_) {
      if (mounted) {
        setState(() => _userCategories = CategoryService.instance.names);
      }
    });
    final serviceName = widget.initialServiceName?.trim();
    if (serviceName != null && serviceName.isNotEmpty) {
      _serviceController.text = serviceName;
      _nameController.text = serviceName;
      final normalized = serviceName.toLowerCase();
      if (normalized.contains('spotify') || normalized.contains('music')) {
        _category = SubscriptionCategory.music;
      } else if (normalized.contains('xbox') ||
          normalized.contains('playstation')) {
        _category = SubscriptionCategory.gaming;
      } else if (normalized.contains('netflix') ||
          normalized.contains('youtube') ||
          normalized.contains('disney') ||
          normalized.contains('video') ||
          normalized.contains('exxen') ||
          normalized.contains('blutv') ||
          normalized.contains('gain')) {
        _category = SubscriptionCategory.entertainment;
      } else {
        _category = SubscriptionCategory.other;
      }
    }
    if (widget.initialAmount != null) {
      _amountController.text = widget.initialAmount!.toStringAsFixed(2);
    }
    _currency = ReceiptScanner.normalizeCurrency(widget.initialCurrency);
    _nextBillingDate = widget.initialRenewalDate ?? _nextBillingDate;
    _descriptionController.text = widget.initialDescription ?? '';
    _categoryName = _category.label;
  }

  @override
  void dispose() {
    _nameController.dispose();
    _amountController.dispose();
    _serviceController.dispose();
    _descriptionController.dispose();
    super.dispose();
  }

  /// Kamera veya galeriden fotoğraf alıp OCR ile formu doldurur.
  Future<void> _scanFromPhoto({required bool camera}) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final file = await ReceiptScanner.pick(camera: camera);
      if (file == null || !mounted) return;
      setState(() => _scanning = true);
      final r = await ReceiptScanner.recognize(file);
      if (!mounted) return;
      final found = <String>[];
      setState(() {
        final name = r.serviceName?.trim() ?? '';
        if (name.isNotEmpty) {
          _serviceController.text = name;
          _nameController.text = name;
          found.add(name);
        }
        if (r.amount != null && r.amount! > 0) {
          _amountController.text = r.amount!.toStringAsFixed(2);
          found.add('${r.amount!.toStringAsFixed(2)} ${r.currency}');
        }
        _currency = r.currency;
        final d = r.transactionDate;
        if (d != null) {
          // Ödeme tarihinden bir sonraki yenilemeyi tahmin et.
          var next = DateTime(d.year, d.month + 1, d.day);
          while (next.isBefore(DateTime.now())) {
            next = DateTime(next.year, next.month + 1, next.day);
          }
          _nextBillingDate = next;
        }
      });
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            found.isEmpty
                ? 'Fotoğraftan bilgi okunamadı. Daha net bir fotoğraf dene veya elle doldur.'
                : 'Bulunan: ${found.join(' · ')}. Kaydetmeden önce kontrol et.',
          ),
        ),
      );
    } catch (_) {
      messenger.showSnackBar(
        const SnackBar(
          content: Text(
            'Fotoğraf okunamadı. Web\'de OCR için backend (uvicorn) açık olmalı.',
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _scanning = false);
    }
  }

  Future<void> _pickRenewalDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _nextBillingDate.isBefore(DateTime.now())
          ? DateTime.now()
          : _nextBillingDate,
      firstDate: DateTime.now(),
      lastDate: DateTime.now().add(const Duration(days: 365 * 5)),
      helpText: tr('Yenilenme tarihini seç'),
    );
    if (picked != null && mounted) {
      setState(() => _nextBillingDate = picked);
    }
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) {
      return;
    }
    if (_serviceController.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Önce bir abonelik servisi seç.')),
      );
      return;
    }
    final amount = double.tryParse(
      _amountController.text.trim().replaceAll(',', '.'),
    );
    if (amount == null || amount <= 0) return;

    final item = SubscriptionModel(
      id: DateTime.now().millisecondsSinceEpoch.toString(),
      name: _nameController.text.trim(),
      service: _serviceController.text.trim().isEmpty
          ? _nameController.text.trim()
          : _serviceController.text.trim(),
      category: _category,
      customCategory:
          _userCategories.contains(_categoryName) &&
              _categoryName != _category.label
          ? _categoryName
          : null,
      amount: amount,
      currency: _currency,
      billingCycle: _billingCycle,
      nextBillingDate: _nextBillingDate,
      startDate: DateTime.now(),
      description: _descriptionController.text.trim(),
      trialStartDate: _trialEndDate == null ? null : DateTime.now(),
      trialEndDate: _trialEndDate,
      logoText: _nameController.text.trim().length > 1
          ? _nameController.text.trim().substring(0, 2).toUpperCase()
          : _nameController.text.trim().toUpperCase(),
      accentColor: const Color(0xFF8B5CF6),
    );

    SubscriptionService.instance.addSubscription(item);
    NotificationService.instance.subscriptionAdded(item);

    if (!mounted) return;
    Navigator.pop(context);
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text('${item.name} aboneliği eklendi.')));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Yeni Abonelik'),
        leading: IconButton(
          onPressed: () => Navigator.pop(context),
          icon: const Icon(Icons.arrow_back_ios_new_rounded),
        ),
      ),
      body: AppBackground(
        imagePath: 'assets/images/4.jpg',
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Form(
              key: _formKey,
              child: ListView(
                children: [
                  const Text(
                    'Aboneliği ekle',
                    style: TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.w800,
                      color: AppColors.text,
                    ),
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'Servisi, ücretini ve yenileme tarihini gir.',
                    style: TextStyle(color: AppColors.muted, height: 1.4),
                  ),
                  const SizedBox(height: 18),
                  _ScanCard(
                    busy: _scanning,
                    onCamera: () => _scanFromPhoto(camera: true),
                    onGallery: () => _scanFromPhoto(camera: false),
                  ),
                  const SizedBox(height: 18),
                  const Text(
                    'Servis',
                    style: TextStyle(
                      color: Color(0xFFB8B2CC),
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 8),
                  SubscriptionServicePicker(
                    selectedName: _serviceController.text.isEmpty
                        ? null
                        : _serviceController.text,
                    onSelected: (selection) {
                      setState(() {
                        _serviceController.text = selection.name;
                        _nameController.text = selection.name;
                        _category = switch (selection.category) {
                          ServiceCatalogCategory.all =>
                            SubscriptionCategory.entertainment,
                          ServiceCatalogCategory.video =>
                            SubscriptionCategory.entertainment,
                          ServiceCatalogCategory.music =>
                            SubscriptionCategory.music,
                          ServiceCatalogCategory.games =>
                            SubscriptionCategory.gaming,
                          ServiceCatalogCategory.shopping =>
                            SubscriptionCategory.other,
                          ServiceCatalogCategory.other =>
                            SubscriptionCategory.other,
                        };
                      });
                    },
                  ),
                  const SizedBox(height: 18),
                  TextFormField(
                    controller: _nameController,
                    decoration: InputDecoration(
                      labelText: tr('Abonelik adı'),
                      hintText: 'Örn. Netflix',
                      helperText: 'Aboneliği tanıyacağın kısa bir ad',
                    ),
                    validator: (value) => value == null || value.trim().isEmpty
                        ? 'Ad gerekli'
                        : null,
                  ),
                  const SizedBox(height: 16),
                  TextFormField(
                    controller: _amountController,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: InputDecoration(
                      labelText: tr('Abonelik ücreti'),
                      hintText: 'Örn. 149,99',
                      helperText: 'Bir ödeme dönemindeki toplam tutarı gir',
                    ),
                    validator: (value) => value == null || value.trim().isEmpty
                        ? 'Ücret gerekli'
                        : (double.tryParse(value.trim().replaceAll(',', '.')) ==
                                  null ||
                              double.parse(value.trim().replaceAll(',', '.')) <=
                                  0)
                        ? 'Geçerli bir tutar gir'
                        : null,
                  ),
                  const SizedBox(height: 16),
                  DropdownButtonFormField<String>(
                    initialValue: _userCategories.contains(_categoryName)
                        ? _categoryName
                        : (_userCategories.isEmpty
                              ? null
                              : _userCategories.first),
                    decoration: InputDecoration(labelText: tr('Kategori')),
                    items: _userCategories
                        .map(
                          (name) =>
                              DropdownMenuItem(value: name, child: Text(name)),
                        )
                        .toList(),
                    onChanged: (value) => setState(() {
                      _categoryName = value ?? 'Diğer';
                      _category = _categoryForName(_categoryName);
                    }),
                  ),
                  const SizedBox(height: 16),
                  InkWell(
                    borderRadius: BorderRadius.circular(28),
                    onTap: _pickRenewalDate,
                    child: InputDecorator(
                      decoration: InputDecoration(
                        labelText: tr('Yenilenme tarihi'),
                        suffixIcon: Icon(Icons.calendar_month_rounded),
                      ),
                      child: Text(
                        '${_twoDigits(_nextBillingDate.day)}.${_twoDigits(_nextBillingDate.month)}.${_nextBillingDate.year}',
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  DropdownButtonFormField<String>(
                    key: ValueKey('currency-$_currency'),
                    initialValue: _currency,
                    decoration: InputDecoration(labelText: tr('Para birimi')),
                    items: ['TRY', 'USD', 'EUR', 'GBP']
                        .map(
                          (value) => DropdownMenuItem(
                            value: value,
                            child: Text(value),
                          ),
                        )
                        .toList(),
                    onChanged: (value) =>
                        setState(() => _currency = value ?? 'TRY'),
                  ),
                  const SizedBox(height: 16),
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    value: _trialEndDate != null,
                    title: const Text('Ücretsiz deneme var'),
                    subtitle: Text(
                      _trialEndDate == null
                          ? 'Deneme bitiş tarihini ekle'
                          : 'Bitiş: ${_twoDigits(_trialEndDate!.day)}.${_twoDigits(_trialEndDate!.month)}.${_trialEndDate!.year}',
                    ),
                    onChanged: (enabled) async {
                      if (!enabled) {
                        setState(() => _trialEndDate = null);
                        return;
                      }
                      final picked = await showDatePicker(
                        context: context,
                        initialDate: DateTime.now().add(
                          const Duration(days: 7),
                        ),
                        firstDate: DateTime.now(),
                        lastDate: DateTime.now().add(const Duration(days: 365)),
                      );
                      if (picked != null && mounted) {
                        setState(() => _trialEndDate = picked);
                      }
                    },
                  ),
                  const SizedBox(height: 16),
                  DropdownButtonFormField<String>(
                    initialValue: _billingCycle,
                    decoration: InputDecoration(labelText: tr('Ödeme dönemi')),
                    items: ['Aylık', 'Yıllık', 'Haftalık']
                        .map(
                          (value) => DropdownMenuItem(
                            value: value,
                            child: Text(value),
                          ),
                        )
                        .toList(),
                    onChanged: (value) =>
                        setState(() => _billingCycle = value ?? 'Aylık'),
                  ),
                  const SizedBox(height: 24),
                  TextFormField(
                    controller: _descriptionController,
                    minLines: 2,
                    maxLines: 4,
                    decoration: InputDecoration(
                      labelText: tr('Açıklama (isteğe bağlı)'),
                      alignLabelWithHint: true,
                    ),
                  ),
                  const SizedBox(height: 24),
                  AppGradientButton(
                    onPressed: _save,
                    child: const Text(
                      'Aboneliği Ekle',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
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

  String _twoDigits(int value) => value.toString().padLeft(2, '0');

  SubscriptionCategory _categoryForName(String name) => switch (name) {
    'Video' => SubscriptionCategory.entertainment,
    'Müzik' => SubscriptionCategory.music,
    'Oyun' => SubscriptionCategory.gaming,
    'Eğitim' => SubscriptionCategory.education,
    'Alışveriş' => SubscriptionCategory.shopping,
    'Bulut Depolama' => SubscriptionCategory.cloud,
    _ => SubscriptionCategory.other,
  };
}

/// Formun üstünde: fotoğraf çek / galeriden seç ile otomatik doldurma.
class _ScanCard extends StatelessWidget {
  const _ScanCard({
    required this.busy,
    required this.onCamera,
    required this.onGallery,
  });
  final bool busy;
  final VoidCallback onCamera;
  final VoidCallback onGallery;

  @override
  Widget build(BuildContext context) => AppCard(
    padding: const EdgeInsets.all(14),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(Icons.document_scanner_rounded, color: AppColors.primaryLight),
            const SizedBox(width: 10),
            const Expanded(
              child: Text(
                'Fatura veya ekran görüntüsünden doldur',
                style: TextStyle(fontWeight: FontWeight.w800),
              ),
            ),
            if (busy)
              const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
          ],
        ),
        const SizedBox(height: 4),
        const Text(
          'Ödeme belgesinin fotoğrafını çek; servis, tutar ve tarih OCR ile okunur.',
          style: TextStyle(color: AppColors.muted, fontSize: 12),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: AppGradientButton(
                height: 44,
                onPressed: busy ? null : onCamera,
                child: const Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.photo_camera_rounded, size: 18),
                    SizedBox(width: 6),
                    Text('Fotoğraf çek'),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: AppSecondaryButton(
                height: 44,
                onPressed: busy ? null : onGallery,
                child: const Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.photo_library_outlined, size: 18),
                    SizedBox(width: 6),
                    Text('Galeriden'),
                  ],
                ),
              ),
            ),
          ],
        ),
      ],
    ),
  );
}
