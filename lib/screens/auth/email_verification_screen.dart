import 'dart:async';

import 'package:flutter/material.dart' hide Text;
import 'package:flutter/material.dart' as m show Text;
import 'package:flutter/services.dart';

import '../../services/auth_service.dart';
import '../../theme/app_theme.dart';
import '../../widgets/app_background.dart';
import '../../widgets/app_components.dart';
import '../home/home_screen.dart';
import '../../l10n/text.dart';
import '../../l10n/app_language.dart';

/// E-posta doğrulama ekranı: kayıttan sonra ya da doğrulanmamış bir hesapla
/// giriş denendiğinde açılır. 6 haneli kod girilmeden hesap etkinleşmez.
///
/// - Kod 5 dakika geçerlidir (sayaç gösterilir).
/// - Yeni kod en erken 60 saniye sonra istenebilir (sayaç gösterilir).
/// - En fazla 5 hatalı deneme; sınırları sunucu uygular, ekran mesajını gösterir.
class EmailVerificationScreen extends StatefulWidget {
  const EmailVerificationScreen({
    super.key,
    required this.email,
    this.ticket,
    this.sendOnOpen = false,
  });

  final String email;

  /// Kayıttan hemen sonra açıldığında sunucunun verdiği kod bilgisi.
  final VerificationTicket? ticket;

  /// Girişten gelindiyse (kod yok ya da süresi dolmuş olabilir) açılışta yeni kod iste.
  final bool sendOnOpen;

  @override
  State<EmailVerificationScreen> createState() =>
      _EmailVerificationScreenState();
}

class _EmailVerificationScreenState extends State<EmailVerificationScreen> {
  static const _length = 6;

  final _codeController = TextEditingController();
  final _focusNode = FocusNode();
  Timer? _timer;

  bool _verifying = false;
  bool _sending = false;
  String? _error;
  String? _info;
  String _delivery = 'eposta';

  /// Yeni kod isteyebilmek için kalan saniye.
  int _resendIn = 0;

  /// Kodun geçerliliğinin biteceği an (null: geçerli kod yok/bilinmiyor).
  DateTime? _expiresAt;

  @override
  void initState() {
    super.initState();
    final ticket = widget.ticket;
    if (ticket != null) {
      _applyTicket(ticket);
    } else if (widget.sendOnOpen) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _resend());
    }
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() {
        if (_resendIn > 0) _resendIn--;
      });
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _codeController.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  void _applyTicket(VerificationTicket ticket) {
    _delivery = ticket.delivery;
    _resendIn = ticket.resendSeconds;
    _expiresAt = DateTime.now().add(Duration(seconds: ticket.validSeconds));
  }

  /// Sunucu "Yeni kodu 42 saniye sonra isteyebilirsin." derse sayacı ona ayarla.
  void _syncCooldownFrom(String message) {
    final match = RegExp(r'(\d+) saniye').firstMatch(message);
    if (match != null) _resendIn = int.parse(match.group(1)!);
  }

  Future<void> _resend() async {
    if (_sending || _resendIn > 0) return;
    setState(() {
      _sending = true;
      _error = null;
      _info = null;
    });
    try {
      final ticket = await AppAuthService.resendVerificationCode(widget.email);
      if (!mounted) return;
      setState(() {
        _applyTicket(ticket);
        _codeController.clear();
        _info = tr('Yeni doğrulama kodu e-posta adresine gönderildi.');
      });
      _focusNode.requestFocus();
    } catch (error) {
      if (!mounted) return;
      final message = error.toString();
      setState(() {
        if (RegExp(r'(\d+) saniye').hasMatch(message)) {
          // Kısa süre önce kod gönderilmiş: hata değil, bilgi olarak göster.
          _syncCooldownFrom(message);
          _info = tr('Kısa süre önce bir kod gönderildi. E-postanı kontrol et.');
        } else {
          _error = message;
        }
      });
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _verify() async {
    final code = _codeController.text.trim();
    if (code.length != _length) {
      setState(() => _error = tr('E-postadaki 6 haneli kodu gir.'));
      return;
    }
    setState(() {
      _verifying = true;
      _error = null;
      _info = null;
    });
    try {
      final user = await AppAuthService.verifyEmail(
        email: widget.email,
        code: code,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('E-posta adresin doğrulandı. Hoş geldin!'),
        ),
      );
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute(builder: (_) => HomeScreen(user: user)),
        (route) => false,
      );
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.toString();
        _codeController.clear();
      });
      _focusNode.requestFocus();
    } finally {
      if (mounted) setState(() => _verifying = false);
    }
  }

  String _clock(int seconds) {
    final s = seconds < 0 ? 0 : seconds;
    return '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    LanguageScope.of(context);
    final remaining = _expiresAt?.difference(DateTime.now()).inSeconds;
    final expired = remaining != null && remaining <= 0;
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          tooltip: tr('Geri'),
          onPressed: () => Navigator.pop(context),
          icon: const Icon(Icons.arrow_back_ios_new_rounded),
        ),
      ),
      body: AppBackground(
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 32),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 400),
                child: Column(
                  children: [
                    Container(
                      width: 84,
                      height: 84,
                      decoration: BoxDecoration(
                        color: AppColors.surfaceAlt,
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: AppColors.primary.withValues(alpha: .18),
                          width: 6,
                        ),
                      ),
                      child: const Icon(
                        Icons.mark_email_unread_outlined,
                        color: AppColors.primary,
                        size: 38,
                      ),
                    ),
                    const SizedBox(height: 22),
                    const Text(
                      'E-postanı doğrula',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 26,
                        fontWeight: FontWeight.w800,
                        color: AppColors.text,
                      ),
                    ),
                    const SizedBox(height: 10),
                    const Text(
                      '6 haneli doğrulama kodunu şu adrese gönderdik:',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: AppColors.muted, fontSize: 15.5),
                    ),
                    const SizedBox(height: 4),
                    m.Text(
                      widget.email,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: AppColors.primary,
                        fontWeight: FontWeight.w700,
                        fontSize: 16,
                      ),
                    ),
                    if (_delivery == 'konsol') ...[
                      const SizedBox(height: 12),
                      const _Notice(
                        icon: Icons.warning_amber_rounded,
                        color: AppColors.warning,
                        text:
                            'Geliştirme modu: kod e-posta yerine backend penceresine yazıldı.',
                      ),
                    ],
                    const SizedBox(height: 26),
                    _OtpBoxes(
                      controller: _codeController,
                      focusNode: _focusNode,
                      length: _length,
                      hasError: _error != null,
                      enabled: !_verifying,
                      onCompleted: (_) => _verify(),
                      onChanged: () => setState(() => _error = null),
                    ),
                    const SizedBox(height: 14),
                    if (remaining != null)
                      m.Text(
                        expired
                            ? tr('Kodun süresi doldu. Yeni kod iste.')
                            : '${tr('Kodun geçerlilik süresi:')} ${_clock(remaining)}',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 15,
                          color: expired ? AppColors.danger : AppColors.muted,
                          fontWeight: expired
                              ? FontWeight.w700
                              : FontWeight.w500,
                        ),
                      ),
                    if (_error != null) ...[
                      const SizedBox(height: 12),
                      _Notice(
                        icon: Icons.error_outline_rounded,
                        color: AppColors.danger,
                        text: _error!,
                      ),
                    ],
                    if (_info != null) ...[
                      const SizedBox(height: 12),
                      _Notice(
                        icon: Icons.check_circle_outline_rounded,
                        color: AppColors.success,
                        text: _info!,
                      ),
                    ],
                    const SizedBox(height: 24),
                    AppGradientButton(
                      onPressed: _verifying ? null : _verify,
                      isLoading: _verifying,
                      child: const Text(
                        'Doğrula ve devam et',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const Text(
                          'Kod gelmedi mi?',
                          style: TextStyle(color: AppColors.muted),
                        ),
                        TextButton(
                          onPressed: (_resendIn > 0 || _sending)
                              ? null
                              : _resend,
                          child: _sending
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : m.Text(
                                  _resendIn > 0
                                      ? '${tr('Tekrar gönder')} (${_clock(_resendIn)})'
                                      : tr('Tekrar gönder'),
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                        ),
                      ],
                    ),
                    const Text(
                      'Gelen kutunda yoksa spam / gereksiz klasörüne de bak.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: AppColors.muted, fontSize: 15),
                    ),
                    const SizedBox(height: 6),
                    TextButton.icon(
                      onPressed: () => Navigator.pop(context),
                      icon: const Icon(Icons.edit_outlined, size: 18),
                      label: const Text('E-posta adresini değiştir'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 6 kutulu kod girişi. Görünmez tek bir metin alanı tüm kutuları besler;
/// böylece klavye, yapıştırma ve SMS/e-posta otomatik doldurma çalışır.
class _OtpBoxes extends StatelessWidget {
  const _OtpBoxes({
    required this.controller,
    required this.focusNode,
    required this.length,
    required this.hasError,
    required this.enabled,
    required this.onCompleted,
    required this.onChanged,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final int length;
  final bool hasError;
  final bool enabled;
  final ValueChanged<String> onCompleted;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 58,
    child: Stack(
      children: [
        AnimatedBuilder(
          animation: Listenable.merge([controller, focusNode]),
          builder: (context, _) {
            final code = controller.text;
            return Row(
              children: [
                for (var i = 0; i < length; i++) ...[
                  if (i > 0) const SizedBox(width: 8),
                  Expanded(
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 140),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: i < code.length
                            ? AppColors.surfaceAlt
                            : AppColors.surface,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          width: 1.6,
                          color: hasError
                              ? AppColors.danger
                              : focusNode.hasFocus && i == code.length
                              ? AppColors.primary
                              : AppColors.border,
                        ),
                      ),
                      child: m.Text(
                        i < code.length ? code[i] : '',
                        style: const TextStyle(
                          fontSize: 24,
                          fontWeight: FontWeight.w800,
                          color: AppColors.text,
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            );
          },
        ),
        Positioned.fill(
          child: Opacity(
            opacity: 0,
            child: TextField(
              controller: controller,
              focusNode: focusNode,
              enabled: enabled,
              autofocus: true,
              keyboardType: TextInputType.number,
              maxLength: length,
              showCursor: false,
              autofillHints: const [AutofillHints.oneTimeCode],
              inputFormatters: [
                FilteringTextInputFormatter.digitsOnly,
                LengthLimitingTextInputFormatter(length),
              ],
              decoration: const InputDecoration(
                counterText: '',
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                filled: false,
              ),
              onChanged: (value) {
                onChanged();
                if (value.length == length) onCompleted(value);
              },
            ),
          ),
        ),
      ],
    ),
  );
}

class _Notice extends StatelessWidget {
  const _Notice({required this.icon, required this.color, required this.text});

  final IconData icon;
  final Color color;
  final String text;

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
    decoration: BoxDecoration(
      color: color.withValues(alpha: .08),
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: color.withValues(alpha: .35)),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, color: color, size: 20),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            text,
            style: TextStyle(color: color, fontSize: 15.5, height: 1.3),
          ),
        ),
      ],
    ),
  );
}
