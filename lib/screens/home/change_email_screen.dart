import 'dart:async';

import 'package:flutter/material.dart' hide Text;
import 'package:flutter/services.dart';

import '../../services/app_preferences.dart';
import '../../services/auth_service.dart';
import '../../services/backend_api.dart';
import '../../theme/app_theme.dart';
import '../../widgets/app_background.dart';
import '../../widgets/app_components.dart';
import '../../l10n/text.dart';
import '../../l10n/app_language.dart';
import 'home_screen.dart';

/// Hesabın e-posta adresini değiştirir.
/// 1) Yeni adres + mevcut şifre  2) Yeni adrese gelen 6 haneli kod.
/// Kullanıcı kimliği değişmediği için abonelikler ve tüm kayıtlar aynı hesapta kalır.
class ChangeEmailScreen extends StatefulWidget {
  const ChangeEmailScreen({super.key, required this.currentEmail});

  final String currentEmail;

  @override
  State<ChangeEmailScreen> createState() => _ChangeEmailScreenState();
}

class _ChangeEmailScreenState extends State<ChangeEmailScreen> {
  static final _emailPattern = RegExp(r'^[^@\s]+@[^@\s]+\.[A-Za-z]{2,}$');

  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _codeController = TextEditingController();

  bool _loading = false;
  bool _obscure = true;
  String? _error;
  String? _info;

  /// Kod gönderildiyse yeni adres (2. adım).
  String? _pendingEmail;
  int _resendLeft = 0;
  Timer? _timer;

  @override
  void dispose() {
    _timer?.cancel();
    _emailController.dispose();
    _passwordController.dispose();
    _codeController.dispose();
    super.dispose();
  }

  void _startCountdown(int seconds) {
    _timer?.cancel();
    setState(() => _resendLeft = seconds);
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) return t.cancel();
      setState(() => _resendLeft = _resendLeft > 0 ? _resendLeft - 1 : 0);
      if (_resendLeft == 0) t.cancel();
    });
  }

  /// "Yeni kodu 42 saniye sonra isteyebilirsin." mesajından süreyi alır.
  int? _secondsFrom(String message) {
    final m = RegExp(r'(\d+) saniye').firstMatch(message);
    return m == null ? null : int.tryParse(m.group(1)!);
  }

  Future<void> _sendCode() async {
    if (_pendingEmail == null && !_formKey.currentState!.validate()) return;
    setState(() {
      _loading = true;
      _error = null;
      _info = null;
    });
    try {
      final ticket = await AppAuthService.requestEmailChange(
        newEmail: _emailController.text.trim().toLowerCase(),
        password: _passwordController.text,
      );
      if (!mounted) return;
      setState(() {
        _pendingEmail = ticket.email;
        _codeController.clear();
        _info = tr('Kod gönderildi. E-postanı (spam klasörü dahil) kontrol et.');
      });
      _startCountdown(ticket.resendSeconds);
    } on BackendException catch (e) {
      if (!mounted) return;
      final wait = e.statusCode == 429 ? _secondsFrom(e.message) : null;
      setState(() => _error = e.message);
      if (wait != null) _startCountdown(wait);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _confirm() async {
    final code = _codeController.text.trim();
    if (code.length != 6) {
      setState(() => _error = tr('6 haneli kodu gir.'));
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final profile = await AppAuthService.confirmEmailChange(code);
      // Bu cihazdaki ayarlar, ödeme kayıtları, anket ve ekstreler yeni adrese taşınır.
      await AppPreferences.instance.migrateUserData(widget.currentEmail, profile.email);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('${tr('E-posta adresin güncellendi')}: ${profile.email}')),
      );
      // Oturum yeni adresle yeniden yüklenir; abonelikler sunucudan aynı hesapla gelir.
      Navigator.of(context, rootNavigator: true).pushAndRemoveUntil(
        MaterialPageRoute(builder: (_) => HomeScreen(user: profile)),
        (_) => false,
      );
    } on BackendException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('E-posta Adresini Değiştir')),
    body: AppBackground(
      child: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: AppCard(
                padding: const EdgeInsets.all(22),
                child: _pendingEmail == null ? _formStep() : _codeStep(),
              ),
            ),
          ),
        ),
      ),
    ),
  );

  Widget _header(IconData icon, String title, String text) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Container(
        width: 56,
        height: 56,
        decoration: BoxDecoration(
          color: AppColors.surfaceAlt,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Icon(icon, color: AppColors.primary, size: 30),
      ),
      const SizedBox(height: 14),
      Text(title, style: AppText.sectionTitle),
      const SizedBox(height: 6),
      Text(text, style: AppText.body.copyWith(color: AppColors.muted)),
      const SizedBox(height: 18),
    ],
  );

  Widget _messages() => Column(
    children: [
      if (_error != null)
        _Box(text: _error!, color: AppColors.danger, background: AppColors.dangerBg),
      if (_info != null && _error == null)
        _Box(text: _info!, color: AppColors.success, background: AppColors.successBg),
    ],
  );

  Widget _formStep() => Form(
    key: _formKey,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _header(
          Icons.alternate_email_rounded,
          tr('Yeni e-posta adresi'),
          '${tr('Şu anki adresin')}: ${widget.currentEmail}\n'
          '${tr('Aboneliklerin ve tüm kayıtların aynı hesapta kalır.')}',
        ),
        TextFormField(
          controller: _emailController,
          keyboardType: TextInputType.emailAddress,
          autocorrect: false,
          decoration: InputDecoration(
            hintText: tr('Yeni e-posta adresi'),
            prefixIcon: const Icon(Icons.mail_outline_rounded),
          ),
          validator: (v) {
            final value = v?.trim() ?? '';
            if (value.isEmpty) return tr('E-posta gerekli');
            if (!_emailPattern.hasMatch(value)) return tr('Geçerli bir e-posta adresi girin.');
            if (value.toLowerCase() == widget.currentEmail.toLowerCase()) {
              return tr('Yeni e-posta, şu anki adresinle aynı.');
            }
            return null;
          },
        ),
        const SizedBox(height: 14),
        TextFormField(
          controller: _passwordController,
          obscureText: _obscure,
          decoration: InputDecoration(
            hintText: tr('Mevcut şifren'),
            prefixIcon: const Icon(Icons.lock_outline_rounded),
            suffixIcon: IconButton(
              onPressed: () => setState(() => _obscure = !_obscure),
              icon: Icon(_obscure ? Icons.visibility_off_outlined : Icons.visibility_outlined),
            ),
          ),
          validator: (v) => (v == null || v.isEmpty) ? tr('Şifre gerekli') : null,
        ),
        const SizedBox(height: 18),
        _messages(),
        AppGradientButton(
          onPressed: _loading ? null : _sendCode,
          isLoading: _loading,
          child: const Text('Doğrulama kodu gönder'),
        ),
      ],
    ),
  );

  Widget _codeStep() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _header(
        Icons.mark_email_read_outlined,
        tr('Yeni adresini onayla'),
        '$_pendingEmail ${tr('adresine 6 haneli bir kod gönderdik. Kod 5 dakika geçerli.')}',
      ),
      TextField(
        controller: _codeController,
        keyboardType: TextInputType.number,
        textAlign: TextAlign.center,
        maxLength: 6,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        style: const TextStyle(
          fontSize: 30,
          fontWeight: FontWeight.w800,
          letterSpacing: 12,
          color: AppColors.text,
        ),
        decoration: const InputDecoration(counterText: '', hintText: '••••••'),
        onSubmitted: (_) => _loading ? null : _confirm(),
      ),
      const SizedBox(height: 18),
      _messages(),
      AppGradientButton(
        onPressed: _loading ? null : _confirm,
        isLoading: _loading,
        child: const Text('Onayla ve değiştir'),
      ),
      const SizedBox(height: 10),
      Wrap(
        alignment: WrapAlignment.center,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          TextButton(
            onPressed: _loading || _resendLeft > 0 ? null : _sendCode,
            child: Text(
              _resendLeft > 0
                  ? '${tr('Tekrar gönder')} (0:${_resendLeft.toString().padLeft(2, '0')})'
                  : tr('Tekrar gönder'),
            ),
          ),
          TextButton(
            onPressed: _loading
                ? null
                : () => setState(() {
                    _pendingEmail = null;
                    _error = null;
                    _info = null;
                  }),
            child: const Text('Adresi düzelt'),
          ),
        ],
      ),
    ],
  );
}

class _Box extends StatelessWidget {
  const _Box({required this.text, required this.color, required this.background});
  final String text;
  final Color color, background;

  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(bottom: 14),
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: background,
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: color.withValues(alpha: .6)),
    ),
    child: Text(
      text,
      style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w600, color: color),
    ),
  );
}
