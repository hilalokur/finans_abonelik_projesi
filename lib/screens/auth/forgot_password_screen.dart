import 'package:flutter/material.dart' hide Text;

import '../../services/auth_service.dart';
import '../../theme/app_theme.dart';
import '../../widgets/app_background.dart';
import '../../widgets/app_components.dart';
import '../home/home_screen.dart';
import '../../l10n/text.dart';

/// Şifremi unuttum: 1) e-postaya 6 haneli kod gönder, 2) kod + yeni şifre.
class ForgotPasswordScreen extends StatefulWidget {
  const ForgotPasswordScreen({super.key, this.initialEmail = ''});
  final String initialEmail;

  @override
  State<ForgotPasswordScreen> createState() => _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends State<ForgotPasswordScreen> {
  late final _email = TextEditingController(text: widget.initialEmail);
  final _code = TextEditingController();
  final _password = TextEditingController();
  final _password2 = TextEditingController();
  bool _codeSent = false;
  bool _loading = false;
  bool _obscure = true;
  String? _info;
  String? _error;

  @override
  void dispose() {
    _email.dispose();
    _code.dispose();
    _password.dispose();
    _password2.dispose();
    super.dispose();
  }

  Future<void> _sendCode() async {
    final email = _email.text.trim();
    if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email)) {
      setState(() => _error = 'Geçerli bir e-posta adresi girin.');
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final via = await AppAuthService.sendPasswordResetEmail(email);
      if (!mounted) return;
      setState(() {
        _codeSent = true;
        _info = via == 'konsol'
            ? 'Demo modu: sunucuda e-posta ayarlı olmadığı için kod, backend '
                  'penceresine yazıldı ("[ŞİFRE SIFIRLAMA]" satırı).'
            : 'Bu e-posta kayıtlıysa 6 haneli kod gönderildi. Gelen kutunu ve '
                  'spam klasörünü kontrol et. Kod 15 dakika geçerli.';
      });
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _reset() async {
    if (_code.text.trim().length != 6) {
      setState(() => _error = 'E-postadaki 6 haneli kodu gir.');
      return;
    }
    if (_password.text.length < 6) {
      setState(() => _error = 'Yeni şifre en az 6 karakter olmalı.');
      return;
    }
    if (_password.text != _password2.text) {
      setState(() => _error = 'Şifreler aynı değil.');
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final user = await AppAuthService.resetPassword(
        email: _email.text,
        code: _code.text,
        newPassword: _password.text,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Şifren değiştirildi, giriş yapıldı.')),
      );
      Navigator.pushAndRemoveUntil(
        context,
        MaterialPageRoute(builder: (_) => HomeScreen(user: user)),
        (_) => false,
      );
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  InputDecoration _decoration(String hint, IconData icon, {Widget? suffix}) =>
      InputDecoration(
        hintText: hint,
        prefixIcon: Icon(icon, color: AppColors.primaryLight),
        suffixIcon: suffix,
        filled: true,
        fillColor: const Color(0xF217102B),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(30)),
      );

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Şifremi unuttum')),
    body: AppBackground(
      child: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(22, 18, 22, 28),
          children: [
            Text(
              _codeSent ? '2. Kodu ve yeni şifreni gir' : '1. E-posta adresini yaz',
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 6),
            Text(
              _codeSent
                  ? 'E-postana gelen 6 haneli kodu ve yeni şifreni yaz.'
                  : 'Hesabına kayıtlı e-postaya 6 haneli bir sıfırlama kodu göndereceğiz.',
              style: const TextStyle(color: AppColors.muted),
            ),
            const SizedBox(height: 18),
            TextField(
              controller: _email,
              enabled: !_codeSent,
              keyboardType: TextInputType.emailAddress,
              decoration: _decoration('E-posta adresi', Icons.mail_outline_rounded),
            ),
            if (_codeSent) ...[
              const SizedBox(height: 14),
              TextField(
                controller: _code,
                keyboardType: TextInputType.number,
                maxLength: 6,
                decoration: _decoration('6 haneli kod', Icons.pin_outlined),
              ),
              const SizedBox(height: 6),
              TextField(
                controller: _password,
                obscureText: _obscure,
                decoration: _decoration(
                  'Yeni şifre (en az 6 karakter)',
                  Icons.lock_outline_rounded,
                  suffix: IconButton(
                    onPressed: () => setState(() => _obscure = !_obscure),
                    icon: Icon(_obscure ? Icons.visibility_off_rounded : Icons.visibility_rounded),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: _password2,
                obscureText: _obscure,
                decoration: _decoration('Yeni şifre (tekrar)', Icons.lock_outline_rounded),
              ),
            ],
            if (_info != null) ...[
              const SizedBox(height: 14),
              AppCard(
                child: Text(_info!, style: const TextStyle(color: AppColors.muted)),
              ),
            ],
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(_error!, style: const TextStyle(color: AppColors.lavender)),
            ],
            const SizedBox(height: 18),
            AppGradientButton(
              onPressed: _loading ? null : (_codeSent ? _reset : _sendCode),
              isLoading: _loading,
              child: Text(
                _codeSent ? 'Şifreyi değiştir' : 'Kod gönder',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
            if (_codeSent) ...[
              const SizedBox(height: 8),
              TextButton(
                onPressed: _loading
                    ? null
                    : () => setState(() {
                        _codeSent = false;
                        _info = null;
                        _error = null;
                        _code.clear();
                      }),
                child: const Text('Kod gelmedi mi? E-postayı değiştir / yeniden gönder'),
              ),
            ],
          ],
        ),
      ),
    ),
  );
}
