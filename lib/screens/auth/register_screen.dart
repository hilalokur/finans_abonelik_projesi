import 'package:flutter/material.dart' hide Text;

import '../../services/auth_service.dart';
import '../../services/backend_api.dart';
import '../../theme/app_theme.dart';
import '../../widgets/app_background.dart';
import '../../widgets/app_components.dart';
import 'email_verification_screen.dart';
import '../../l10n/text.dart';
import '../../l10n/app_language.dart';

/// Kayıt ekranı. Bilgiler gönderilince hesap DOĞRULANMAMIŞ olarak açılır ve
/// e-postaya 6 haneli kod gider; kullanıcı doğrulama ekranına yönlendirilir.
/// Kod girilmeden hesap etkinleşmez ve giriş yapılamaz.
class RegisterScreen extends StatefulWidget {
  const RegisterScreen({super.key});

  @override
  State<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends State<RegisterScreen> {
  static final _emailPattern = RegExp(
    r"^[A-Za-z0-9._%+\-]+@[A-Za-z0-9\-]+(\.[A-Za-z0-9\-]+)*\.[A-Za-z]{2,}$",
  );

  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmController = TextEditingController();
  bool _loading = false;

  /// Ekranda kalıcı gösterilen hata (SnackBar birkaç saniyede kayboluyordu).
  String? _error;

  /// Kod gönderilmiş olabilir (zaman aşımı vb.): "Kodu gir" düğmesi gösterilir.
  bool _canEnterCode = false;
  bool _obscurePassword = true;
  bool _obscureConfirm = true;

  @override
  void dispose() {
    _nameController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    _confirmController.dispose();
    super.dispose();
  }

  void _openVerification({VerificationTicket? ticket}) {
    final email = _emailController.text.trim().toLowerCase();
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => EmailVerificationScreen(email: email, ticket: ticket),
      ),
    );
  }

  /// Bilgileri gönder: hesap açılır (doğrulanmamış), e-postaya kod gider.
  Future<void> _register() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _loading = true;
      _error = null;
      _canEnterCode = false;
    });
    try {
      final email = _emailController.text.trim().toLowerCase();
      final ticket = await AppAuthService.register(
        fullName: _nameController.text.trim(),
        email: email,
        password: _passwordController.text,
      );
      if (!mounted) return;
      _openVerification(ticket: ticket);
    } on BackendException catch (e) {
      if (!mounted) return;
      if (e.statusCode == 429) {
        // Bu adrese az önce kod gönderilmiş: doğrudan kod ekranına geç
        _openVerification();
        return;
      }
      setState(() {
        _error = e.message;
        // zaman aşımında e-posta yine de gitmiş olabilir
        _canEnterCode = e.statusCode == 408;
      });
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      leading: IconButton(
        onPressed: () => Navigator.pop(context),
        icon: const Icon(Icons.arrow_back_ios_new_rounded),
      ),
    ),
    body: AppBackground(
      child: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(24, 4, 24, 32),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 380),
              child: _formStep(),
            ),
          ),
        ),
      ),
    ),
  );

  Widget _formStep() => Column(
    key: const ValueKey('form'),
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const Text(
        'Hesabını oluştur',
        style: TextStyle(fontSize: 28, fontWeight: FontWeight.w800),
      ),
      const SizedBox(height: 8),
      const Text(
        'Kullandığın e-posta adresine bir doğrulama kodu göndereceğiz.',
        style: TextStyle(color: AppColors.muted, fontSize: 16),
      ),
      const SizedBox(height: 26),
      Form(
        key: _formKey,
        child: Column(
          children: [
            TextFormField(
              controller: _nameController,
              textCapitalization: TextCapitalization.words,
              decoration: InputDecoration(
                hintText: tr('Ad Soyad'),
                prefixIcon: const Icon(Icons.person_outline_rounded),
              ),
              validator: (value) => (value == null || value.trim().isEmpty)
                  ? tr('Ad soyad gerekli')
                  : null,
            ),
            const SizedBox(height: 14),
            TextFormField(
              controller: _emailController,
              keyboardType: TextInputType.emailAddress,
              autocorrect: false,
              decoration: InputDecoration(
                hintText: tr('E-posta adresi'),
                prefixIcon: const Icon(Icons.mail_outline_rounded),
              ),
              validator: (value) {
                final v = value?.trim() ?? '';
                if (v.isEmpty) return tr('E-posta gerekli');
                if (!_emailPattern.hasMatch(v)) {
                  return tr('Geçerli bir e-posta adresi girin.');
                }
                return null;
              },
            ),
            const SizedBox(height: 14),
            TextFormField(
              controller: _passwordController,
              obscureText: _obscurePassword,
              decoration: InputDecoration(
                hintText: tr('Şifre'),
                prefixIcon: const Icon(Icons.lock_outline_rounded),
                suffixIcon: IconButton(
                  onPressed: () =>
                      setState(() => _obscurePassword = !_obscurePassword),
                  icon: Icon(
                    _obscurePassword
                        ? Icons.visibility_off_outlined
                        : Icons.visibility_outlined,
                  ),
                ),
              ),
              validator: (value) {
                if (value == null || value.isEmpty) return tr('Şifre gerekli');
                if (value.length < 6) {
                  return tr('Şifre en az 6 karakter olmalı');
                }
                return null;
              },
            ),
            const SizedBox(height: 14),
            TextFormField(
              controller: _confirmController,
              obscureText: _obscureConfirm,
              decoration: InputDecoration(
                hintText: tr('Şifre Tekrar'),
                prefixIcon: const Icon(Icons.lock_reset_rounded),
                suffixIcon: IconButton(
                  onPressed: () =>
                      setState(() => _obscureConfirm = !_obscureConfirm),
                  icon: Icon(
                    _obscureConfirm
                        ? Icons.visibility_off_outlined
                        : Icons.visibility_outlined,
                  ),
                ),
              ),
              validator: (value) => value != _passwordController.text
                  ? tr('Şifreler eşleşmiyor')
                  : null,
            ),
            const SizedBox(height: 22),
            AppGradientButton(
              onPressed: _loading ? null : _register,
              isLoading: _loading,
              child: const Text(
                'Doğrulama kodu gönder',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: 14),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: AppColors.dangerBg,
                  borderRadius: BorderRadius.circular(14),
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
                          fontSize: 15.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            if (_canEnterCode) ...[
              const SizedBox(height: 10),
              AppSecondaryButton(
                onPressed: () => _openVerification(),
                child: const Text('Kod geldi, kodu gir'),
              ),
            ],
          ],
        ),
      ),
      const SizedBox(height: 18),
      Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Text(
            'Zaten hesabın var mı?',
            style: TextStyle(color: AppColors.muted),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text(
              'Giriş yap',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    ],
  );
}
