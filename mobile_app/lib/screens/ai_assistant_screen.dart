import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/disease_info.dart';
import '../services/language_service.dart';
import '../utils/theme.dart';

class AiAssistantScreen extends StatefulWidget {
  const AiAssistantScreen({
    super.key,
    required this.cropName,
    required this.diseaseName,
    required this.diseaseInfo,
  });

  final String cropName;
  final String diseaseName;
  final DiseaseInfo diseaseInfo;

  @override
  State<AiAssistantScreen> createState() => _AiAssistantScreenState();
}

class _AiAssistantScreenState extends State<AiAssistantScreen> {
  final TextEditingController _controller = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  final List<({String text, bool isUser})> _messages = [];
  bool _initialized = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_initialized) {
      _initialized = true;
      final isAr = context.read<LanguageService>().language.isArabic;
      final initialQuestion = isAr
          ? 'اشرح لي هذا التشخيص بلغة بسيطة. هل يجب إزالة الأوراق المصابة؟'
          : 'Explain this diagnosis in simple language. Should I remove the spotted leaves?';
      _messages.add((text: initialQuestion, isUser: true));
      _messages.add((text: _generateReply(initialQuestion, isAr), isUser: false));
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _sendMessage(String text) {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return;
    final isAr = context.read<LanguageService>().language.isArabic;

    setState(() {
      _messages.add((text: trimmed, isUser: true));
      _messages.add((text: _generateReply(trimmed, isAr), isUser: false));
      _controller.clear();
    });

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOut,
        );
      }
    });
  }

  String _generateReply(String query, bool isAr) {
    final q = query.toLowerCase();
    final info = widget.diseaseInfo;

    if (q.contains('cause') || q.contains('spread') || q.contains('سبب') || q.contains('ينتشر')) {
      if (info.spread.isNotEmpty) return info.spread;
      if (info.favorableConditions.isNotEmpty) {
        return info.favorableConditions.join('\n• ');
      }
      return isAr
          ? 'تنتشر هذه الإصابة غالباً عبر الرطوبة العالية وبقايا المحصول المصاب في التربة أو رذاذ الري العلوي.'
          : 'This condition commonly spreads through infected plant debris, soil splash during overhead watering, and humid weather.';
    }

    if (q.contains('prevent') || q.contains('treat') || q.contains('manage') || q.contains('وقاي') || q.contains('علاج') || q.contains('أمنع')) {
      final tips = [...info.culturalControl, ...info.preventionTips];
      if (tips.isNotEmpty) {
        return tips.take(3).map((e) => '• $e').join('\n');
      }
      return isAr
          ? '• اروِ النبات عند مستوى التربة لتجنب بلل الأوراق.\n• أزل الأوراق السفلية المصابة وتخلص منها بعيداً.\n• اتبع الدورة الزراعية في الموسم القادم.'
          : '• Water at the base of the plant to keep foliage dry.\n• Prune heavily affected lower leaves safely.\n• Rotate crops with non-host plants each season.';
    }

    if (q.contains('symptom') || q.contains('sign') || q.contains('look') || q.contains('أعراض') || q.contains('علامات')) {
      if (info.symptoms.isNotEmpty) {
        return info.symptoms.take(3).map((e) => '• $e').join('\n');
      }
      return isAr
          ? 'راقب ظهور بقع داكنة أو اصفرار حول حواف الأوراق السفلية وتطورها تدريجياً.'
          : 'Look for dark brown spots, yellowing halos around lesions, and premature drop of lower leaves.';
    }

    // Default simple explanation
    final desc = info.description.isNotEmpty
        ? info.description
        : (isAr
            ? '${widget.diseaseName} حالة شائعة تصيب أوراق ${widget.cropName} وتبدأ غالباً في الأوراق السفلية القديمة.'
            : '${widget.diseaseName} is a common leaf condition affecting ${widget.cropName}, typically starting on older, lower leaves.');
    final action = isAr
        ? '\n\nإزالة الأوراق السفلية شديدة الإصابة بأدوات نظيفة والري عند مستوى التربة يساعدان في إبطاء انتشارها.'
        : '\n\nGently removing heavily spotted lower leaves with clean shears and watering at the soil level can help slow it down.';
    return '$desc$action';
  }

  @override
  Widget build(BuildContext context) {
    final isAr = context.watch<LanguageService>().language.isArabic;

    final suggested = isAr
        ? [
            'ما أسباب هذه الإصابة؟',
            'كيف يمكنني الوقاية منها؟',
            'ما الأعراض التي أراقبها؟',
          ]
        : [
            'What causes it?',
            'How can I prevent it?',
            'What symptoms should I look for?',
          ];

    return Scaffold(
      backgroundColor: AppColors.backgroundCream,
      appBar: AppBar(
        title: Text(
          isAr ? 'المساعد الزراعي الذكي' : 'AI Assistant',
          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 18),
        ),
      ),
      body: Column(
        children: [
          Expanded(
            child: ListView(
              controller: _scrollController,
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
              children: [
                // Current Context Card
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: AppColors.healthyBg,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          color: AppColors.primaryDark,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: const Icon(Icons.eco_outlined, color: Colors.white, size: 20),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              isAr ? 'سياق الفحص الحالي' : 'Current Context',
                              style: const TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color: AppColors.primaryEmerald,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '${widget.cropName} · ${widget.diseaseName}',
                              style: const TextStyle(
                                fontSize: 15.5,
                                fontWeight: FontWeight.w800,
                                color: AppColors.primaryDark,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                // Disclaimer Banner
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  decoration: BoxDecoration(
                    color: AppColors.cardSurface,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: AppColors.cardBorder),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Padding(
                        padding: EdgeInsets.only(top: 2),
                        child: Icon(Icons.info_outline_rounded, size: 17, color: AppColors.textSecondary),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          isAr
                              ? 'إجابات المساعد إرشادية ولا تغني عن استشارة مهندس زراعي مختص.'
                              : 'AI responses are informational and do not replace a certified agronomist.',
                          style: const TextStyle(
                            fontSize: 12,
                            color: AppColors.textSecondary,
                            height: 1.35,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                // Chat Bubbles
                for (final msg in _messages)
                  Align(
                    alignment: msg.isUser
                        ? AlignmentDirectional.centerEnd
                        : AlignmentDirectional.centerStart,
                    child: Container(
                      margin: const EdgeInsets.only(bottom: 12),
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
                      constraints: BoxConstraints(
                        maxWidth: MediaQuery.sizeOf(context).width * 0.80,
                      ),
                      decoration: BoxDecoration(
                        color: msg.isUser ? AppColors.primaryDark : AppColors.cardSurface,
                        borderRadius: BorderRadiusDirectional.only(
                          topStart: const Radius.circular(18),
                          topEnd: const Radius.circular(18),
                          bottomStart: Radius.circular(msg.isUser ? 18 : 4),
                          bottomEnd: Radius.circular(msg.isUser ? 4 : 18),
                        ),
                        border: msg.isUser ? null : Border.all(color: AppColors.cardBorder),
                      ),
                      child: Text(
                        msg.text,
                        style: TextStyle(
                          fontSize: 14,
                          height: 1.45,
                          color: msg.isUser ? Colors.white : AppColors.textPrimary,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          // Suggested Questions + Input Bar
          Container(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
            decoration: const BoxDecoration(
              color: AppColors.backgroundCream,
              border: Border(top: BorderSide(color: AppColors.cardBorder)),
            ),
            child: SafeArea(
              top: false,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    isAr ? 'أسئلة مقترحة' : 'Suggested questions',
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: suggested.map((q) {
                      return InkWell(
                        onTap: () => _sendMessage(q),
                        borderRadius: BorderRadius.circular(20),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                          decoration: BoxDecoration(
                            color: AppColors.cardSurface,
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(color: AppColors.cardBorder),
                          ),
                          child: Text(
                            q,
                            style: const TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: AppColors.textPrimary,
                            ),
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _controller,
                          textInputAction: TextInputAction.send,
                          onSubmitted: _sendMessage,
                          decoration: InputDecoration(
                            hintText: isAr ? 'اسأل عن هذا التشخيص...' : 'Ask about this diagnosis...',
                            isDense: true,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      SizedBox(
                        height: 48,
                        width: 48,
                        child: FilledButton(
                          onPressed: () => _sendMessage(_controller.text),
                          style: FilledButton.styleFrom(
                            padding: EdgeInsets.zero,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                          child: const Icon(Icons.send_rounded, size: 20),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}