import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/disease_info.dart';
import '../models/prediction.dart';
import '../services/api_client.dart';
import '../services/auth_service.dart';
import '../services/disease_info_service.dart';
import '../services/language_service.dart';
import '../utils/theme.dart';

/// Timeout for assistant chat requests. Longer than the default API timeout
/// because the AI provider may need several seconds to generate a reply.
const _chatTimeout = Duration(seconds: 75);

class AiAssistantScreen extends StatefulWidget {
  const AiAssistantScreen({
    super.key,
    required this.cropName,
    required this.diseaseName,
    required this.diseaseInfo,
    required this.diseaseInfoLanguage,
    this.confidence,
    this.topPredictions,
  });

  final String cropName;
  final String diseaseName;
  final DiseaseInfo diseaseInfo;

  /// Language used to load [diseaseInfo], so we can detect when query
  /// language differs and reload disease info accordingly.
  final AppLanguage diseaseInfoLanguage;

  /// Genuine on-device model confidence (0–1). Only passed when a real scan
  /// produced it; never fabricated.
  final double? confidence;

  /// Genuine on-device top predictions from the result screen. Only passed
  /// when a real scan produced them; never fabricated.
  final List<Prediction>? topPredictions;

  @override
  State<AiAssistantScreen> createState() => _AiAssistantScreenState();
}

class _AiAssistantScreenState extends State<AiAssistantScreen> {
  final TextEditingController _controller = TextEditingController();
  final ScrollController _scrollController = ScrollController();

  // Messages displayed in the UI. Each entry records whether it came from the
  // backend (online AI response) or the local fallback (offline guidance), so
  // local replies are never mixed into backend-persisted conversation history.
  final List<
    ({
      String text,
      bool isUser,
      bool online, // true = backend reply, false = local fallback
      String?
      provider, // backend provider name for online replies (e.g. "mock")
    })
  >
  _messages = [];

  String? _sessionId;
  bool _isSending = false;
  String? _error;
  bool get _onlineCapable => _auth.isLoggedIn && !_auth.isGuest;

  late final AuthService _auth;
  late final ApiClient _api;
  late final LanguageService _language;
  late int _conversationEpoch;

  bool get _isAr => _language.language.isArabic;

  @override
  void initState() {
    super.initState();
    _auth = context.read<AuthService>();
    _api = context.read<ApiClient>();
    _language = context.read<LanguageService>();
    _conversationEpoch = _auth.sessionEpoch;
    _auth.addListener(_onAuthChanged);
    unawaited(_initializeConversation());
  }

  @override
  void dispose() {
    _auth.removeListener(_onAuthChanged);
    _controller.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _onAuthChanged() {
    if (!mounted || _conversationEpoch == _auth.sessionEpoch) return;
    setState(() {
      _conversationEpoch = _auth.sessionEpoch;
      _messages.clear();
      _sessionId = null;
      _isSending = false;
      _error = null;
    });
    unawaited(_initializeConversation());
  }

  bool _isCurrent(int epoch) => mounted && _auth.sessionEpoch == epoch;

  Future<void> _initializeConversation() {
    final question = _isAr
        ? 'اشرح لي هذا التشخيص بلغة بسيطة. هل يجب إزالة الأوراق المصابة؟'
        : 'Explain this diagnosis in simple language. Should I remove the spotted leaves?';
    return _sendMessage(question);
  }

  /// Builds the diagnosis context from the widget's DiseaseInfo. Only genuine
  /// scan data is sent; no image paths, bytes, or fabricated values.
  Map<String, dynamic>? _buildDiagnosisContext() {
    final info = widget.diseaseInfo;
    final context = <String, dynamic>{};
    if (info.crop.isNotEmpty) context['crop'] = info.crop;
    if (info.diseaseName.isNotEmpty) context['disease'] = info.diseaseName;
    if (info.id.isNotEmpty) context['disease_id'] = info.id;
    if (widget.confidence != null) {
      context['confidence'] = widget.confidence;
    }
    if (widget.topPredictions != null && widget.topPredictions!.isNotEmpty) {
      context['top_predictions'] = widget.topPredictions!
          .map(
            (p) => <String, dynamic>{
              'disease': p.label,
              if (p.confidence > 0) 'confidence': p.confidence,
            },
          )
          .toList();
    }
    return context.isNotEmpty ? context : null;
  }

  Future<void> _sendMessage(String text) async {
    final question = text.trim();
    if (question.isEmpty || _isSending) return;

    final epoch = _auth.sessionEpoch;
    final language = _detectQueryLanguage(question);
    setState(() {
      _controller.clear();
      _isSending = true;
      _error = null;
    });

    String? errorMessage;
    var questionShown = false;
    try {
      final session = await _auth.beginRegisteredUserSession();
      if (!_isCurrent(epoch)) return;
      setState(() {
        _messages.add((
          text: question,
          isUser: true,
          online: session != null,
          provider: null,
        ));
      });
      questionShown = true;
      _scrollToBottom();

      if (session != null) {
        final data = await _api.assistantChat(
          accessToken: session.token,
          message: question,
          language: language.code,
          context: _buildDiagnosisContext(),
          sessionId: _sessionId,
          timeout: _chatTimeout,
        );
        if (!_isCurrent(epoch)) return;
        final reply = data['reply'];
        if (reply is! String || reply.trim().isEmpty) {
          throw const ApiException('INVALID_RESPONSE', 'Empty assistant reply');
        }
        final sessionId = data['session_id'];
        if (sessionId is String && sessionId.isNotEmpty) _sessionId = sessionId;
        // The API language hint is not a guarantee of the generated text.
        // Keep the persisted session ID but never display a clearly wrong-language
        // reply as if it matched the user's question.
        if (!_matchesLanguage(reply, language)) {
          throw const ApiException(
            'ASSISTANT_LANGUAGE_MISMATCH', 'Unexpected response language.',
          );
        }
        final provider = data['provider'];
        setState(() {
          _messages.add((
            text: reply,
            isUser: false,
            online: true,
            provider: provider is String ? provider : null,
          ));
          _isSending = false;
        });
        _scrollToBottom();
        return;
      } else if (_onlineCapable) {
        errorMessage = _isAr
            ? 'تعذر الوصول إلى جلسة الحساب. يتم عرض إرشادات محلية.'
            : 'Account session unavailable. Showing local guidance.';
      }
    } on ApiException catch (error) {
      if (!_isCurrent(epoch)) return;
      await _auth.handleUserSessionApiFailure(epoch, error);
      if (!_isCurrent(epoch)) return;
      if (error.code == 'CHAT_SESSION_NOT_FOUND') _sessionId = null;
      errorMessage = _errorMessage(error, _isAr);
    } catch (_) {
      if (!_isCurrent(epoch)) return;
      errorMessage = AuthService.authErrorMessage('UNKNOWN', isAr: _isAr);
    }

    String reply;
    try {
      reply = await _generateReply(question, language);
      if (!_matchesLanguage(reply, language)) {
        reply = _localLimitation(language);
      }
    } catch (_) {
      reply = _localLimitation(language);
    }
    if (!_isCurrent(epoch)) return;
    setState(() {
      if (!questionShown) {
        _messages.add((
          text: question,
          isUser: true,
          online: false,
          provider: null,
        ));
      }
      _messages.add((
        text: reply,
        isUser: false,
        online: false,
        provider: null,
      ));
      _isSending = false;
      _error = errorMessage;
    });
    _scrollToBottom();
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollController.hasClients) return;
      _scrollController.animateTo(
        _scrollController.position.maxScrollExtent,
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOut,
      );
    });
  }

  String _errorMessage(ApiException error, bool isAr) {
    if (error.code == 'NETWORK_TIMEOUT') {
      return isAr
          ? 'تأخر رد الخادم. يتم عرض إرشادات محلية؛ يمكنك المحاولة لاحقًا.'
          : 'Server response timed out. Showing local guidance; try again later.';
    }
    if (error.code == 'NETWORK_ERROR' ||
        error.code == 'API_NOT_CONFIGURED' ||
        error.code == 'ASSISTANT_LANGUAGE_MISMATCH' ||
        error.code == 'INVALID_RESPONSE' ||
        error.code.startsWith('AI_PROVIDER_') ||
        (error.statusCode ?? 0) >= 500) {
      return isAr
          ? 'تعذر الحصول على رد من المساعد عبر الإنترنت. يتم عرض إرشادات محلية.'
          : 'Online assistant unavailable. Showing local guidance.';
    }
    return AuthService.authErrorMessage(error.code, isAr: isAr);
  }

  static final _heading = RegExp(r'^#{1,6}\s+(.+)$');
  static final _bullet = RegExp(r'^[-*]\s+');
  static final _emphasis = RegExp(r'\*\*([^*]+)\*\*|\*([^*]+)\*');

  List<InlineSpan> _parseMarkdown(String text, TextStyle style) {
    final spans = <InlineSpan>[];
    for (final line in text.split('\n')) {
      if (spans.isNotEmpty) spans.add(const TextSpan(text: '\n'));
      final heading = _heading.firstMatch(line);
      final headingStyle = heading == null
          ? style
          : style.copyWith(
              fontSize: (style.fontSize ?? 14) + 2,
              fontWeight: FontWeight.bold,
            );
      final body = heading?.group(1) ?? line.replaceFirst(_bullet, '• ');
      var offset = 0;
      for (final match in _emphasis.allMatches(body)) {
        if (offset < match.start) {
          spans.add(
            TextSpan(
              text: body.substring(offset, match.start),
              style: headingStyle,
            ),
          );
        }
        final bold = match.group(1);
        spans.add(
          TextSpan(
            text: bold ?? match.group(2),
            style: bold == null
                ? headingStyle.copyWith(fontStyle: FontStyle.italic)
                : headingStyle.copyWith(fontWeight: FontWeight.bold),
          ),
        );
        offset = match.end;
      }
      spans.add(TextSpan(text: body.substring(offset), style: headingStyle));
    }
    return spans;
  }

  // Arabic script takes precedence for mixed questions containing English
  // crop names or scientific terms. Numbers and punctuation alone are neutral.
  static final _arabicLetters = RegExp(
    r'[\u0620-\u063F\u0641-\u064A\u066E-\u066F\u0671-\u06D3\u06FA-\u06FC\u0750-\u077F\u08A0-\u08C9]',
  );
  static final _latinLetters = RegExp(r'[A-Za-z]');

  AppLanguage _detectQueryLanguage(String text) {
    if (_arabicLetters.hasMatch(text)) return AppLanguage.arabic;
    if (_latinLetters.hasMatch(text)) return AppLanguage.english;
    return _language.language;
  }

  bool _matchesLanguage(String text, AppLanguage language) {
    final hasArabic = _arabicLetters.hasMatch(text);
    final hasLatin = _latinLetters.hasMatch(text);
    if (!hasArabic && !hasLatin) return true;
    return language.isArabic ? hasArabic : !hasArabic && hasLatin;
  }

  String _localLimitation(AppLanguage language) => language.isArabic
      ? 'لا تتوفر إرشادات محلية كافية لهذا السؤال. اتصل بالإنترنت أو استشر مختصًا زراعيًا.'
      : 'Local guidance is limited for this question. Connect to the internet or consult an agricultural specialist.';

  /// Generates a local fallback reply for the given query in the specified
  /// language. Reloads disease info in the query language when it differs
  /// from the language used to load the widget's diseaseInfo, so that
  /// Arabic questions receive Arabic responses and English questions
  /// receive English responses regardless of the app language setting.
  Future<String> _generateReply(String query, AppLanguage language) async {
    final q = query.toLowerCase();

    // Reload disease info in the query language if it differs from what
    // the widget was constructed with, so that Arabic questions receive
    // Arabic disease data and English questions receive English data.
    var info = widget.diseaseInfo;
    if (language != widget.diseaseInfoLanguage) {
      try {
        info = await DiseaseInfoService().findById(info.id, language: language);
      } catch (_) {
        info = DiseaseInfo.fallback(info.diseaseName, language: language);
      }
    }

    String localized(String value) =>
        value.trim().isNotEmpty && _matchesLanguage(value, language)
            ? value
            : '';
    List<String> localizedList(Iterable<String> values) =>
        values.map(localized).where((value) => value.isNotEmpty).toList();

    if (q.contains('explain') || q.contains('اشرح') || q.contains('معنى')) {
      final detail = localized(info.description);
      final advice = localizedList([
        ...info.culturalControl, ...info.preventionTips,
      ]).take(2);
      return [
        if (detail.isNotEmpty) detail else _localLimitation(language),
        ...advice.map((tip) => '• $tip'),
      ].join('\n');
    }

    // Cause / spread
    if (q.contains('cause') ||
        q.contains('spread') ||
        q.contains('سبب') ||
        q.contains('ينتشر')) {
      final spread = localized(info.spread);
      if (spread.isNotEmpty) return spread;
      final conditions = localizedList(info.favorableConditions);
      if (conditions.isNotEmpty) {
        return conditions.join('\n• ');
      }
      return language.isArabic
          ? 'تنتشر هذه الإصابة غالباً عبر الرطوبة العالية وبقايا المحصول المصاب في التربة أو رذاذ الري العلوي.'
          : 'This condition commonly spreads through infected plant debris, soil splash during overhead watering, and humid weather.';
    }

    // Prevention / treatment / management
    if (q.contains('prevent') ||
        q.contains('treat') ||
        q.contains('manage') ||
        q.contains('وقاي') ||
        q.contains('علاج') ||
        q.contains('أمنع') ||
        q.contains('عالج') ||
        q.contains('اعالج') ||
        q.contains('مكافح')) {
      final tips = localizedList([
        ...info.culturalControl, ...info.preventionTips,
      ]);
      if (tips.isNotEmpty) {
        return tips.take(3).map((e) => '• $e').join('\n');
      }
      return language.isArabic
          ? '• اروِ النبات عند مستوى التربة لتجنب بلل الأوراق.\n• أزل الأوراق السفلية المصابة وتخلص منها بعيداً.\n• اتبع الدورة الزراعية في الموسم القادم.'
          : '• Water at the base of the plant to keep foliage dry.\n• Prune heavily affected lower leaves safely.\n• Rotate crops with non-host plants each season.';
    }

    // Symptoms
    if (q.contains('symptom') ||
        q.contains('sign') ||
        q.contains('look') ||
        q.contains('أعراض') ||
        q.contains('علامات')) {
      final symptoms = localizedList(info.symptoms);
      if (symptoms.isNotEmpty) {
        return symptoms.take(3).map((e) => '• $e').join('\n');
      }
      return language.isArabic
          ? 'راقب ظهور بقع داكنة أو اصفرار حول حواف الأوراق السفلية وتطورها تدريجياً.'
          : 'Look for dark brown spots, yellowing halos around lesions, and premature drop of lower leaves.';
    }

    // Disease description / what is this
    if (q.contains('what') ||
        q.contains('describe') ||
        q.contains('description') ||
        q.contains('what is') ||
        q.contains('what are') ||
        q.contains('ماذا') ||
        q.contains('وصف') ||
        q.contains('تعريف') ||
        q.contains('ايه') ||
        q.contains('إيه')) {
      final description = localized(info.description);
      return description.isNotEmpty ? description : _localLimitation(language);
    }

    // Basic plant care
    if (q.contains('care') ||
        q.contains('water') ||
        q.contains('fertil') ||
        q.contains('light') ||
        q.contains('sun') ||
        q.contains('رعاية') ||
        q.contains('ماء') ||
        q.contains('ري') ||
        q.contains('سماد') ||
        q.contains('ضوء') ||
        q.contains('شمس')) {
      if (language.isArabic) {
        return '• روِ النبات عند مستوى التربة لتجنب بلل الأوراق.\n• تأكد من وجود تهوية جيدة بين النباتات.\n• افحص الأوراق أسبوعياً للبحث عن بقع أو تغير في اللون.\n• أزل الأوراق السفلية المصابة وتخلص منها بعيداً.\n• اتبع الدورة الزراعية في الموسم القادم.';
      }
      return '• Water at the base of the plant to keep foliage dry.\n• Ensure good airflow between plants.\n• Inspect leaves weekly for early spots or discoloration.\n• Remove heavily infected lower leaves safely.\n• Rotate crops with non-host plants each season.';
    }

    // Default: honest limitation instead of pretending to know
    return language.isArabic
        ? 'عذراً، لا أملك معلومات كافية للإجابة على هذا السؤال بالتحديد. يرجى استشارة مهندس زراعي مختص للحصول على مشورة دقيقة.'
        : 'I do not have enough information to answer that specific question. Please consult a certified agricultural specialist for accurate advice.';
  }

  Widget _messageText(String text, {required bool isUser}) {
    final style = TextStyle(
      fontSize: 14,
      height: 1.45,
      color: isUser ? Colors.white : AppColors.textPrimary,
    );
    return Text.rich(
      TextSpan(
        text: isUser ? text : null,
        children: isUser ? null : _parseMarkdown(text, style),
      ),
      style: style,
      textDirection: _detectQueryLanguage(text).isArabic
          ? TextDirection.rtl
          : TextDirection.ltr,
    );
  }

  @override
  Widget build(BuildContext context) {
    final isAr = _isAr;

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
                        child: const Icon(
                          Icons.eco_outlined,
                          color: Colors.white,
                          size: 20,
                        ),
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
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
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
                        child: Icon(
                          Icons.info_outline_rounded,
                          size: 17,
                          color: AppColors.textSecondary,
                        ),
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
                // Online/offline status banner
                if (!_onlineCapable)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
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
                          child: Icon(
                            Icons.info_outline_rounded,
                            size: 17,
                            color: AppColors.textSecondary,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            isAr
                                ? 'الإرشادات محلية فقط. سجّل الدخول لاستخدام المساعد عبر الإنترنت.'
                                : 'Local guidance only. Sign in to use the online assistant.',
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
                if (_error != null)
                  Container(
                    margin: const EdgeInsets.only(top: 8),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.cardSurface,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: AppColors.textSecondary),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Padding(
                          padding: EdgeInsets.only(top: 2),
                          child: Icon(
                            Icons.error_outline_rounded,
                            size: 17,
                            color: AppColors.textSecondary,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            _error!,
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
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 13,
                      ),
                      constraints: BoxConstraints(
                        maxWidth: MediaQuery.sizeOf(context).width * 0.80,
                      ),
                      decoration: BoxDecoration(
                        color: msg.isUser
                            ? AppColors.primaryDark
                            : msg.online
                            ? AppColors.cardSurface
                            : AppColors.healthyBg.withValues(alpha: 0.6),
                        borderRadius: BorderRadiusDirectional.only(
                          topStart: const Radius.circular(18),
                          topEnd: const Radius.circular(18),
                          bottomStart: Radius.circular(msg.isUser ? 18 : 4),
                          bottomEnd: Radius.circular(msg.isUser ? 4 : 18),
                        ),
                        border: msg.isUser
                            ? null
                            : Border.all(color: AppColors.cardBorder),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (!msg.isUser)
                            Padding(
                              padding: const EdgeInsets.only(top: 2, right: 6),
                              child: Text(
                                msg.online
                                    ? (msg.provider == 'mock'
                                          ? isAr
                                                ? 'ذكاء اصطناعي تجريبي'
                                                : 'Mock AI'
                                          : isAr
                                          ? 'المساعد الذكي'
                                          : 'AI Assistant')
                                    : isAr
                                    ? 'محلي'
                                    : 'Local',
                                style: const TextStyle(
                                  fontSize: 10,
                                  color: AppColors.textSecondary,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          Expanded(
                            child: _messageText(msg.text, isUser: msg.isUser),
                          ),
                        ],
                      ),
                    ),
                  ),
                if (_isSending)
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: Container(
                      margin: const EdgeInsets.only(bottom: 12),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 13,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.cardSurface,
                        borderRadius: BorderRadiusDirectional.only(
                          topStart: const Radius.circular(18),
                          topEnd: const Radius.circular(18),
                          bottomEnd: const Radius.circular(18),
                        ),
                        border: Border.all(color: AppColors.cardBorder),
                      ),
                      child: SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          valueColor: AlwaysStoppedAnimation(
                            AppColors.primaryDark,
                          ),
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
                        onTap: _isSending ? null : () => _sendMessage(q),
                        borderRadius: BorderRadius.circular(20),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 7,
                          ),
                          decoration: BoxDecoration(
                            color: _isSending
                                ? AppColors.cardSurface.withValues(alpha: 0.5)
                                : AppColors.cardSurface,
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
                          onSubmitted: _isSending ? null : _sendMessage,
                          enabled: !_isSending,
                          decoration: InputDecoration(
                            hintText: isAr
                                ? 'اسأل عن هذا التشخيص...'
                                : 'Ask about this diagnosis...',
                            isDense: true,
                            enabled: !_isSending,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      SizedBox(
                        height: 48,
                        width: 48,
                        child: FilledButton(
                          onPressed: _isSending
                              ? null
                              : () => _sendMessage(_controller.text),
                          style: FilledButton.styleFrom(
                            padding: EdgeInsets.zero,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                          child: _isSending
                              ? SizedBox(
                                  width: 20,
                                  height: 20,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    valueColor: AlwaysStoppedAnimation(
                                      Colors.white,
                                    ),
                                  ),
                                )
                              : const Icon(Icons.send_rounded, size: 20),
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
