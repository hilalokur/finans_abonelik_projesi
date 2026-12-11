import 'package:flutter/material.dart' hide Text;

import '../../services/assistant_service.dart';
import '../../services/usage_survey_service.dart';
import '../../theme/app_theme.dart';
import '../../widgets/app_background.dart';
import 'add_subscription_screen.dart';
import 'usage_survey_screen.dart';
import '../../l10n/text.dart';
import '../../l10n/app_language.dart';

class _Message {
  const _Message(this.text, {required this.fromUser, this.reply});
  final String text;
  final bool fromUser;
  final AssistantReply? reply;
}

/// Abonelik asistanı: kullanıcının sorularını kendi verileri üzerinden yanıtlar.
class AssistantScreen extends StatefulWidget {
  const AssistantScreen({super.key});

  @override
  State<AssistantScreen> createState() => _AssistantScreenState();
}

class _AssistantScreenState extends State<AssistantScreen> {
  final _assistant = AssistantService.instance;
  final _input = TextEditingController();
  final _scroll = ScrollController();
  late final List<_Message> _messages = [
    _Message(_assistant.welcome.text, fromUser: false, reply: _assistant.welcome),
  ];

  @override
  void initState() {
    super.initState();
    UsageSurveyService.instance.load();
  }

  @override
  void dispose() {
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _ask(String text) {
    final question = text.trim();
    if (question.isEmpty) return;
    final reply = _assistant.answer(question);
    setState(() {
      _messages
        ..add(_Message(question, fromUser: true))
        ..add(_Message(reply.text, fromUser: false, reply: reply));
      _input.clear();
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.animateTo(
          _scroll.position.maxScrollExtent,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOut,
        );
      }
    });
  }

  void _runAction(AssistantAction action) {
    final page = switch (action) {
      AssistantAction.openSurvey => const UsageSurveyScreen(),
      AssistantAction.addSubscription => const AddSubscriptionScreen(),
      AssistantAction.scanReceipt => const AddSubscriptionScreen(),
    };
    Navigator.push(context, MaterialPageRoute(builder: (_) => page));
  }

  String _actionLabel(AssistantAction action) => switch (action) {
    AssistantAction.openSurvey => 'Kullanım anketini aç',
    AssistantAction.addSubscription => 'Abonelik ekle',
    AssistantAction.scanReceipt => 'Fotoğraftan ekle',
  };

  @override
  Widget build(BuildContext context) {
    final last = _messages.lastWhere((m) => !m.fromUser).reply;
    final chips = (last?.suggestions.isNotEmpty ?? false)
        ? last!.suggestions
        : AssistantService.defaultSuggestions;
    return Scaffold(
      appBar: AppBar(
        title: const Row(
          children: [
            Icon(Icons.smart_toy_outlined),
            SizedBox(width: 8),
            Text('Abonelik Asistanı'),
          ],
        ),
      ),
      body: AppBackground(
        child: SafeArea(
          child: Column(
            children: [
              Expanded(
                child: ListView.builder(
                  controller: _scroll,
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                  itemCount: _messages.length,
                  itemBuilder: (context, i) => _bubble(_messages[i]),
                ),
              ),
              SizedBox(
                height: 44,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  children: [
                    for (final s in chips)
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ActionChip(
                          label: Text(s),
                          onPressed: () => _ask(s),
                        ),
                      ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 6, 12, 12),
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _input,
                        textInputAction: TextInputAction.send,
                        onSubmitted: _ask,
                        decoration: InputDecoration(
                          hintText: tr('Bir soru yaz… (ör. Netflix ne kadar?)'),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    IconButton.filled(
                      onPressed: () => _ask(_input.text),
                      icon: const Icon(Icons.send_rounded),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _bubble(_Message m) {
    final action = m.reply?.action;
    return Align(
      alignment: m.fromUser ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        constraints: BoxConstraints(
          maxWidth: MediaQuery.of(context).size.width * 0.8,
        ),
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: m.fromUser ? AppColors.primary : AppColors.surfaceSolid,
          borderRadius: BorderRadius.only(
            topLeft: const Radius.circular(18),
            topRight: const Radius.circular(18),
            bottomLeft: Radius.circular(m.fromUser ? 18 : 4),
            bottomRight: Radius.circular(m.fromUser ? 4 : 18),
          ),
          border: m.fromUser
              ? null
              : Border.all(color: AppColors.surfaceAlt),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(m.text, style: const TextStyle(height: 1.35)),
            if (action != null) ...[
              const SizedBox(height: 8),
              OutlinedButton(
                onPressed: () => _runAction(action),
                child: Text(_actionLabel(action)),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
