import 'package:flutter/material.dart' hide Text;
import 'package:flutter/services.dart';

import '../../models/user_profile.dart';
import '../../services/app_preferences.dart';
import '../../services/payment_record_service.dart';
import '../../services/push_notification_service.dart';
import '../../services/subscription_service.dart';
import '../../services/usage_survey_service.dart';
import '../../widgets/app_bottom_navigation.dart';
import '../../widgets/app_components.dart';
import 'add_subscription_screen.dart';
import 'analysis_screen.dart';
import 'calendar_screen.dart';
import 'dashboard_screen.dart';
import 'profile_screen.dart';
import 'subscriptions_screen.dart';
import '../../l10n/text.dart';
import '../../l10n/app_language.dart';

/// Uygulamanın ana iskeleti.
///
/// Her sekmenin KENDİ gezinme yığını (Navigator) vardır: bir sekmede açılan
/// detay, ekleme, ayarlar vb. sayfalar o sekmenin içinde açılır, böylece alt
/// menü her sayfada görünür kalır ve sekmeler arasında geçiş hiç kesilmez.
/// Başka sekmeye geçip geri dönünce kalınan sayfa korunur; aynı sekmeye
/// tekrar dokunmak o sekmenin ilk sayfasına döner.
class HomeScreen extends StatefulWidget {
  final UserProfile user;

  const HomeScreen({super.key, required this.user});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _selectedIndex = 0;
  final _navigatorKeys = List.generate(5, (_) => GlobalKey<NavigatorState>());

  @override
  void initState() {
    super.initState();
    _loadUserPreferences();
  }

  Future<void> _loadUserPreferences() async {
    await AppPreferences.instance.initializeForUser(widget.user.email);
    await PaymentRecordService.instance.load();
    // Telefon bildirimleri: izin iste ve ödeme hatırlatmalarını kur (web'de atlanır).
    PushNotificationService.instance.init().catchError((Object e) {
      debugPrint('Bildirimler kurulamadı: $e');
    });
    try {
      await SubscriptionService.instance.loadForCurrentUser();
      await UsageSurveyService.instance.syncFromServer();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Abonelikler yüklenemedi: $error')),
      );
    }
  }

  NavigatorState? get _currentNavigator =>
      _navigatorKeys[_selectedIndex].currentState;

  void _selectTab(int index) {
    if (index == _selectedIndex) {
      // Aynı sekmeye tekrar dokunuldu: o sekmenin ilk sayfasına dön.
      _currentNavigator?.popUntil((route) => route.isFirst);
      return;
    }
    setState(() => _selectedIndex = index);
  }

  /// Android geri tuşu: önce açık sekmedeki sayfayı kapat, sonra Ana Sayfa'ya
  /// dön, Ana Sayfa'daysa uygulamadan çık.
  void _handleBack() {
    final nav = _currentNavigator;
    if (nav != null && nav.canPop()) {
      nav.pop();
    } else if (_selectedIndex != 0) {
      setState(() => _selectedIndex = 0);
    } else {
      SystemNavigator.pop();
    }
  }

  void _pushAddSubscription() => _navigatorKeys[1].currentState?.push(
    MaterialPageRoute(builder: (_) => const AddSubscriptionScreen()),
  );

  /// Ana Sayfa'daki "Abonelik Ekle": Abonelikler sekmesine geçip ekleme
  /// sayfasını orada açar (alt menü görünür kalır).
  void _openAddSubscription() {
    setState(() => _selectedIndex = 1);
    WidgetsBinding.instance.addPostFrameCallback((_) => _pushAddSubscription());
  }

  Widget _tabRoot(int index) => switch (index) {
    0 => DashboardScreen(
      user: widget.user,
      onAddSubscription: _openAddSubscription,
      onShowSubscriptions: () => _selectTab(1),
    ),
    1 => Stack(
      children: [
        const Positioned.fill(child: SubscriptionsScreen()),
        Positioned(
          right: 18,
          bottom: 18,
          child: AppGradientFab(
            onPressed: _pushAddSubscription,
            tooltip: tr('Abonelik ekle'),
          ),
        ),
      ],
    ),
    2 => const CalendarScreen(),
    3 => const AnalysisScreen(),
    _ => ProfileScreen(user: widget.user),
  };

  Widget _tabNavigator(int index) => Navigator(
    key: _navigatorKeys[index],
    onGenerateRoute: (settings) => MaterialPageRoute(
      settings: settings,
      builder: (_) => _tabRoot(index),
    ),
  );

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: false,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) _handleBack();
    },
    child: LayoutBuilder(
      builder: (context, constraints) {
        // Bilgisayar/geniş tablet: yan menü; telefon: alt menü.
        final wide = constraints.maxWidth >= 1000;
        final pages = IndexedStack(
          index: _selectedIndex,
          children: List.generate(5, _tabNavigator),
        );
        if (wide) {
          return Scaffold(
            body: Row(
              children: [
                AppSideNavigation(
                  currentIndex: _selectedIndex,
                  onSelect: _selectTab,
                ),
                const VerticalDivider(width: 1, thickness: 1),
                Expanded(child: AppPage(child: pages)),
              ],
            ),
          );
        }
        return Scaffold(
          body: AppPage(child: pages),
          bottomNavigationBar: AppBottomNavigation(
            currentIndex: _selectedIndex,
            onSelect: _selectTab,
          ),
        );
      },
    ),
  );
}
