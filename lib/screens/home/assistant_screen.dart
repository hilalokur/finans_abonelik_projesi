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
        title: Row(
          children: [
            Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(
                gradient: AppColors.heroGradient,
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Icon(
                Icons.smart_toy_outlined,
                color: AppColors.onPrimary,
              ),
            ),
            const SizedBox(width: 12),
            const Flexible(child: Text('Finans Asistanı')),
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
              Container(
                width: double.infinity,
                color: AppColors.surface,
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (final s in chips)
                        Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: ActionChip(
                            avatar: const Icon(
                              Icons.help_outline_rounded,
                              size: 20,
                              color: AppColors.primary,
                            ),
                            label: Text(
                              s,
                              style: const TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w600,
                                color: AppColors.text,
                              ),
                            ),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 10,
                            ),
                            onPressed: () => _ask(s),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              Container(
                color: AppColors.surface,
                padding: const EdgeInsets.fromLTRB(12, 6, 12, 12),
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _input,
                        textInputAction: TextInputAction.send,
                        onSubmitted: _ask,
                        style: const TextStyle(fontSize: 17),
                        minLines: 1,
                        maxLines: 4,
                        decoration: InputDecoration(
                          hintText: tr('Bir soru yaz… (ör. Netflix ne kadar?)'),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    IconButton.filled(
                      tooltip: tr('Gönder'),
                      style: IconButton.styleFrom(
                        minimumSize: const Size(56, 56),
                        backgroundColor: AppColors.primary,
                      ),
                      onPressed: () => _ask(_input.text),
                      icon: const Icon(
                        Icons.send_rounded,
                        color: AppColors.onPrimary,
                      ),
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

  /// Para tutarlarını (ör. "1.468,77 TL", "TRY 99.99") kalın göstermek için.
  static final _moneyPattern = RegExp(
    r'(?:(?:TL|TRY|USD|EUR|GBP)\s?-?\d[\d.,]*\d)|(?:-?\d[\d.,]*\s?(?:TL|TRY|USD|EUR|GBP))',
  );

  List<TextSpan> _spans(String text, Color color) {
    final spans = <TextSpan>[];
    var last = 0;
    for (final match in _moneyPattern.allMatches(text)) {
      if (match.start > last) {
        spans.add(TextSpan(text: text.substring(last, match.start)));
      }
      spans.add(
        TextSpan(
          text: match.group(0),
          style: const TextStyle(fontWeight: FontWeight.w800),
        ),
      );
      last = match.end;
    }
    if (last < text.length) spans.add(TextSpan(text: text.substring(last)));
    return spans;
  }

  Widget _bubble(_Message m) {
    final action = m.reply?.action;
    final fg = m.fromUser ? AppColors.onPrimary : AppColors.text;
    return Align(
      alignment: m.fromUser ? Alignment.centerRight : Alignment.centerLeft,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          if (!m.fromUser) ...[
            Container(
              width: 36,
              height: 36,
              margin: const EdgeInsets.only(bottom: 10),
              decoration: const BoxDecoration(
                color: AppColors.surfaceAlt,
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.smart_toy_outlined,
                size: 20,
                color: AppColors.primary,
              ),
            ),
            const SizedBox(width: 8),
          ],
          Flexible(
            child: Container(
              constraints: BoxConstraints(
                maxWidth: MediaQuery.of(context).size.width > 900
                    ? 640
                    : MediaQuery.of(context).size.width * 0.78,
              ),
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              decoration: BoxDecoration(
                color: m.fromUser ? AppColors.primary : AppColors.surfaceSolid,
                borderRadius: BorderRadius.only(
                  topLeft: const Radius.circular(18),
                  topRight: const Radius.circular(18),
                  bottomLeft: Radius.circular(m.fromUser ? 18 : 4),
                  bottomRight: Radius.circular(m.fromUser ? 4 : 18),
                ),
                border: m.fromUser ? null : Border.all(color: AppColors.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Semantics(
                    label: tr(m.text),
                    excludeSemantics: true,
                    child: RichText(
                      textScaler: MediaQuery.textScalerOf(context),
                      text: TextSpan(
                        style: TextStyle(fontSize: 17, height: 1.4, color: fg),
                        children: _spans(tr(m.text), fg),
                      ),
                    ),
                  ),
                  if (action != null) ...[
                    const SizedBox(height: 10),
                    OutlinedButton(
                      onPressed: () => _runAction(action),
                      child: Text(_actionLabel(action)),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
