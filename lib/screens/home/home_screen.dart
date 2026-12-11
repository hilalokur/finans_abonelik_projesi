import 'package:flutter/material.dart' hide Text;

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
import 'assistant_screen.dart';
import 'calendar_screen.dart';
import 'dashboard_screen.dart';
import 'profile_screen.dart';
import 'subscriptions_screen.dart';
import '../../l10n/text.dart';
import '../../l10n/app_language.dart';

class HomeScreen extends StatefulWidget {
  final UserProfile user;

  const HomeScreen({super.key, required this.user});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _selectedIndex = 0;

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

  @override
  Widget build(BuildContext context) {
    final pages = <Widget>[
      DashboardScreen(
        user: widget.user,
        onAddSubscription: _openAddSubscription,
        onShowSubscriptions: () => setState(() => _selectedIndex = 1),
      ),
      const SubscriptionsScreen(),
      const CalendarScreen(),
      const AnalysisScreen(),
      ProfileScreen(user: widget.user),
    ];

    return Scaffold(
      body: IndexedStack(index: _selectedIndex, children: pages),
      floatingActionButton: _selectedIndex == 1
          ? AppGradientFab(
              onPressed: _openAddSubscription,
              tooltip: tr('Abonelik ekle'),
            )
          : _selectedIndex == 0
          ? FloatingActionButton.extended(
              heroTag: 'assistant',
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const AssistantScreen()),
              ),
              icon: const Icon(Icons.smart_toy_outlined),
              label: const Text('Asistan'),
            )
          : null,
      floatingActionButtonLocation: FloatingActionButtonLocation.endFloat,
      bottomNavigationBar: AppBottomNavigation(
        currentIndex: _selectedIndex,
        onSelect: (index) => setState(() => _selectedIndex = index),
      ),
    );
  }

  void _openAddSubscription() {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const AddSubscriptionScreen()),
    );
  }
}
