import 'package:flutter/material.dart' hide Text;
import 'package:flutter/material.dart' as m show Text;

import '../../models/user_profile.dart';
import '../../services/app_preferences.dart';
import '../../services/auth_service.dart';
import '../../services/currency_service.dart';
import '../../theme/app_theme.dart';
import '../../widgets/app_background.dart';
import '../../widgets/app_components.dart';
import '../auth/login_screen.dart';
import 'change_email_screen.dart';
import 'notifications_screen.dart';
import 'settings_screen.dart';
import '../../l10n/text.dart';
import '../../l10n/app_language.dart';

class ProfileScreen extends StatelessWidget {
  const ProfileScreen({super.key, required this.user});

  final UserProfile user;

  @override
  Widget build(BuildContext context) => AppBackground(
    child: SafeArea(
      child: AnimatedBuilder(
        animation: Listenable.merge([
          AppPreferences.instance,
          AppLanguage.instance,
        ]),
        builder: (context, _) {
          final prefs = AppPreferences.instance;
          return ListView(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
            children: [
              Semantics(
                header: true,
                child: const Text('Profil', style: AppText.pageTitle),
              ),
              const SizedBox(height: 18),
              AppCard(
                padding: EdgeInsets.zero,
                child: InkWell(
                  borderRadius: BorderRadius.circular(18),
                  onTap: () => _showAccount(context),
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Row(
                      children: [
                        Container(
                          width: 68,
                          height: 68,
                          decoration: const BoxDecoration(
                            gradient: AppColors.heroGradient,
                            shape: BoxShape.circle,
                          ),
                          alignment: Alignment.center,
                          child: m.Text(
                            user.fullName.trim().isEmpty
                                ? '?'
                                : user.fullName.trim()[0].toUpperCase(),
                            style: const TextStyle(
                              fontSize: 30,
                              fontWeight: FontWeight.w800,
                              color: AppColors.onPrimary,
                            ),
                          ),
                        ),
                        const SizedBox(width: 16),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              m.Text(
                                user.fullName,
                                style: const TextStyle(
                                  fontSize: 23,
                                  fontWeight: FontWeight.w800,
                                  color: AppColors.text,
                                ),
                              ),
                              const SizedBox(height: 4),
                              m.Text(
                                user.email,
                                style: const TextStyle(
                                  fontSize: 16,
                                  color: AppColors.muted,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const Icon(
                          Icons.chevron_right_rounded,
                          color: AppColors.muted,
                          size: 30,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 18),
              AppResponsiveGrid(
                maxColumns: 2,
                minItemWidth: 380,
                spacing: 12,
                children: [
                  _ProfileTile(
                    icon: Icons.account_circle_outlined,
                    title: 'Hesap Bilgileri',
                    onTap: () => _showAccount(context),
                  ),
                  _ProfileTile(
                    icon: Icons.alternate_email_rounded,
                    title: 'E-posta Adresini Değiştir',
                    subtitle: user.email,
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => ChangeEmailScreen(currentEmail: user.email),
                      ),
                    ),
                  ),
                  _ProfileTile(
                    icon: Icons.notifications_none_rounded,
                    title: 'Bildirimler',
                    subtitle: prefs.notificationsEnabled ? 'Açık' : 'Kapalı',
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => const NotificationsScreen(),
                      ),
                    ),
                    trailing: Switch(
                      value: prefs.notificationsEnabled,
                      onChanged: prefs.setNotificationsEnabled,
                    ),
                  ),
                  _ProfileTile(
                    icon: Icons.currency_exchange_rounded,
                    title: 'Para Birimi',
                    subtitle: prefs.currency == 'TRY' ? 'TL (TRY)' : prefs.currency,
                    onTap: () => _choose(
                      context,
                      title: 'Para Birimi',
                      options: {
                        for (final c in CurrencyService.supportedCurrencies)
                          c: c == 'TRY' ? 'TL (TRY)' : c,
                      },
                      selected: prefs.currency,
                      onSelected: prefs.setCurrency,
                    ),
                  ),
                  _ProfileTile(
                    icon: Icons.language_rounded,
                    title: 'Dil Seçimi',
                    subtitle: AppLanguage.instance.isEnglish ? 'English' : 'Türkçe',
                    onTap: () => _choose(
                      context,
                      title: 'Dil Seçimi',
                      options: const {'tr': 'Türkçe', 'en': 'English'},
                      selected: AppLanguage.instance.code,
                      onSelected: AppLanguage.instance.setCode,
                    ),
                  ),
                  _ProfileTile(
                    icon: Icons.format_size_rounded,
                    title: 'Yazı Boyutu',
                    subtitle:
                        AppPreferences.textScaleLabels[prefs.textScale] ?? 'Normal',
                    onTap: () => _choose(
                      context,
                      title: 'Yazı Boyutu',
                      options: AppPreferences.textScaleLabels,
                      selected: prefs.textScale,
                      onSelected: prefs.setTextScale,
                    ),
                  ),
                  _ProfileTile(
                    icon: Icons.settings_outlined,
                    title: 'Ayarlar',
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(builder: (_) => const SettingsScreen()),
                    ),
                  ),
                  _ProfileTile(
                    icon: Icons.help_outline_rounded,
                    title: 'Yardım ve Destek',
                    onTap: () => _showInfo(
                      context,
                      'Yardım ve destek',
                      'Destek için uygulama yöneticisiyle iletişime geçebilirsin.',
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 28),
              const Divider(),
              const SizedBox(height: 16),
              SizedBox(
                height: 56,
                child: OutlinedButton.icon(
                  onPressed: () async {
                    await AppAuthService.signOut();
                    if (!context.mounted) return;
                    // Kök gezinici: sekme içinde değil, tüm uygulamada girişe dön.
                    Navigator.of(context, rootNavigator: true).pushAndRemoveUntil(
                      MaterialPageRoute(builder: (_) => const LoginScreen()),
                      (route) => false,
                    );
                  },
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.danger,
                    backgroundColor: AppColors.dangerBg,
                    side: const BorderSide(color: AppColors.danger, width: 1.6),
                  ),
                  icon: const Icon(Icons.logout_rounded),
                  label: const Text('Çıkış Yap'),
                ),
              ),
            ],
          );
        },
      ),
    ),
  );

  /// Seçenek listesi (para birimi, dil, yazı boyutu) — büyük, kolay seçilebilir.
  Future<void> _choose(
    BuildContext context, {
    required String title,
    required Map<String, String> options,
    required String selected,
    required ValueChanged<String> onSelected,
  }) async {
    final value = await showDialog<String>(
      context: context,
      builder: (dialogContext) => SimpleDialog(
        title: Text(title),
        children: [
          for (final entry in options.entries)
            ListTile(
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 24,
                vertical: 6,
              ),
              leading: Icon(
                entry.key == selected
                    ? Icons.radio_button_checked_rounded
                    : Icons.radio_button_off_rounded,
                color: AppColors.primary,
              ),
              title: Text(entry.value),
              onTap: () => Navigator.pop(dialogContext, entry.key),
            ),
        ],
      ),
    );
    if (value != null) onSelected(value);
  }

  void _showAccount(BuildContext context) {
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Hesap Bilgileri'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              user.fullName,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 6),
            Text(user.email, style: const TextStyle(color: AppColors.muted)),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Tamam'),
          ),
        ],
      ),
    );
  }

  void _showInfo(BuildContext context, String title, String message) {
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Tamam'),
          ),
        ],
      ),
    );
  }
}

class _ProfileTile extends StatelessWidget {
  const _ProfileTile({
    required this.icon,
    required this.title,
    required this.onTap,
    this.subtitle,
    this.trailing,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final VoidCallback onTap;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => AppCard(
    padding: EdgeInsets.zero,
    child: InkWell(
      borderRadius: BorderRadius.circular(18),
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(minHeight: 76),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          children: [
            Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                color: AppColors.surfaceAlt,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Icon(icon, color: AppColors.primary, size: 26),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: AppText.cardTitle),
                  if (subtitle != null)
                    Text(subtitle!, style: AppText.caption),
                ],
              ),
            ),
            trailing ??
                const Icon(
                  Icons.chevron_right_rounded,
                  color: AppColors.muted,
                  size: 28,
                ),
          ],
        ),
      ),
    ),
  );
}
