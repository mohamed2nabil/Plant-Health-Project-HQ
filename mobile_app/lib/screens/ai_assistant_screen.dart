import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/disease_info.dart';
import '../models/prediction.dart';
import '../services/api_client.dart';
import '../services/auth_service.dart';
import '../services/language_service.dart';
import '../utils/theme.dart';

/// Timeout for assistant chat requests. Longer than the default API timeout
/// because the AI provider may need several seconds to generate a reply.
const _chatTimeout = Duration(seconds: 30);

class AiAssistantScreen extends StatefulWidget {
  const AiAssistantScreen({
    super.key,
    required this.cropName,
    required this.diseaseName,
    required this.diseaseInfo,
    this.confidence,
    this.topPredictions,
  });

  final String cropName;
  final String diseaseName;
  final DiseaseInfo diseaseInfo;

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
  final List<({
    String text,
    bool isUser,
    bool online, // true = backend reply, false = local fallback
    String? provider, // backend provider name for online replies (e.g. "mock")
  })> _messages = [];

  String? _sessionId;
  bool _isSending = false;
  String? _error;
  bool _onlineCapable = false; // registered user with a usable JWT

  bool _disposed = false;
  late final AuthService _auth;
  late final ApiClient _api;
  late final LanguageService _language;

  /// Epoch of the account whose request is currently active. Used to prevent
  /// a stale response from a previous account from resetting the loading
  /// state of a newer account's in-flight request.
  int? _activeRequestEpoch;

  bool get _isAr => _language.language.isArabic;

  @override
  void initState() {
    super.initState();
    _auth = context.read<AuthService>();
    _api = context.read<ApiClient>();
    _language = context.read<LanguageService>();
    _onlineCapable = _auth.isLoggedIn && !_auth.isGuest;
    _auth.addListener(_onAuthChanged);
    _initializeConversation();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_disposed) {
      _onlineCapable = _auth.isLoggedIn && !_auth.isGuest;
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _auth.removeListener(_onAuthChanged);
    _controller.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  /// Called when the AuthService notifies listeners (e.g. account switch,
  /// logout, session expiry). Clears all account-specific state so messages,
  /// session IDs, loading states, and errors from a previous account cannot
  /// leak into the new account's conversation.
  void _onAuthChanged() {
    if (_disposed || !mounted) return;
    setState(() {
      _messages.clear();
      _sessionId = null;
      _isSending = false;
      _error = null;
      _activeRequestEpoch = null;
    });
    _initializeConversation();
  }

  /// Captures the current auth epoch and user id before an asynchronous
  /// request. Returns null when the user is not a registered user.
  Future<({String token, int userId, int epoch})?> _captureSession() async {
    if (_disposed) return null;
    final session = await _auth.beginRegisteredUserSession();
    if (session == null) return null;
    return (
      token: session.token,
      userId: session.userId,
      epoch: session.epoch,
    );
  }

  /// Revalidates that the session has not changed since [epoch] was captured.
  /// Returns false when the account or session has switched.
  bool _sessionStillCurrent(int epoch, int userId) {
    if (_disposed) return false;
    return _auth.isUserSessionCurrent(epoch: epoch, userId: userId);
  }

  Future<void> _initializeConversation() async {
    if (_disposed) return;

    final isAr = _isAr;
    final initialQuestion = isAr
        ? 'اشرح لي هذا التشخيص بلغة بسيطة. هل يجب إزالة الأوراق المصابة؟'
        : 'Explain this diagnosis in simple language. Should I remove the spotted leaves?';

    final session = await _captureSession();
    if (session == null) {
      // Guest or logged out: use local guidance only.
      if (!_disposed && mounted) {
        setState(() {
          _messages.add((text: initialQuestion, isUser: true, online: false, provider: null));
          _messages.add((
            text: _generateReply(initialQuestion, isAr),
            isUser: false,
            online: false,
            provider: null,
          ));
        });
      }
      return;
    }

    if (!_sessionStillCurrent(session.epoch, session.userId)) return;

    final context = _buildDiagnosisContext();
    try {
      final data = await _api.assistantChat(
        accessToken: session.token,
        message: initialQuestion,
        language: _isAr ? 'ar' : 'en',
        context: context,
        timeout: _chatTimeout,
      );

      if (!_sessionStillCurrent(session.epoch, session.userId)) return;
      if (_disposed || !mounted) return;

      _sessionId = data['session_id'] as String?;
      setState(() {
        _messages.add((text: initialQuestion, isUser: true, online: true, provider: null));
        _messages.add((
          text: data['reply'] as String? ?? '',
          isUser: false,
          online: true,
          provider: data['provider'] as String?,
        ));
        _error = null;
      });
    } on ApiException catch (error) {
      if (!_sessionStillCurrent(session.epoch, session.userId)) return;
      if (_disposed || !mounted) return;
      _auth.handleUserSessionApiFailure(session.epoch, error);
      setState(() {
        _messages.add((text: initialQuestion, isUser: true, online: false, provider: null));
        _messages.add((
          text: _generateReply(initialQuestion, isAr),
          isUser: false,
          online: false,
          provider: null,
        ));
        _error = _errorMessage(error, isAr);
      });
    } catch (_) {
      if (!_sessionStillCurrent(session.epoch, session.userId)) return;
      if (_disposed || !mounted) return;
      setState(() {
        _messages.add((text: initialQuestion, isUser: true, online: false, provider: null));
        _messages.add((
          text: _generateReply(initialQuestion, isAr),
          isUser: false,
          online: false,
          provider: null,
        ));
        _error = _isAr
            ? 'تعذر الاتصال بالمساعد الذكي. يتم استخدام الإرشاد المحلي بدلاً منه.'
            : 'Could not reach the AI assistant. Using local guidance instead.';
      });
    }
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
          .map((p) => <String, dynamic>{
            'disease': p.label,
            if (p.confidence > 0) 'confidence': p.confidence,
          })
          .toList();
    }
    return context.isNotEmpty ? context : null;
  }

  Future<void> _sendMessage(String text) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return;
    if (_isSending) return; // prevent concurrent sends and duplicates

    final isAr = _isAr;

    final session = await _captureSession();
    final bool online = session != null && _onlineCapable;

    // Track which account's request is active so a stale response from a
    // previous account cannot reset a newer account's loading state.
    _activeRequestEpoch = session?.epoch;

    // Optimistically show the user message.
    if (!_disposed && mounted) {
      setState(() {
        _messages.add((text: trimmed, isUser: true, online: online, provider: null));
        _controller.clear();
        _isSending = true;
        _error = null;
      });
    }

    _scrollToBottom();

    if (!online) {
      // Guest or logged out: local guidance only, never sent to backend.
      final reply = _generateReply(trimmed, isAr);
      if (!_disposed && mounted) {
        setState(() {
          _messages.add((text: reply, isUser: false, online: false, provider: null));
          _isSending = false;
        });
      }
      _scrollToBottom();
      return;
    }

    if (!_sessionStillCurrent(session.epoch, session.userId)) {
      if (!_disposed && mounted) {
        setState(() => _isSending = false);
      }
      return;
    }

    final context = _buildDiagnosisContext();
    try {
      final data = await _api.assistantChat(
        accessToken: session.token,
        message: trimmed,
        language: _isAr ? 'ar' : 'en',
        context: context,
        sessionId: _sessionId,
        timeout: _chatTimeout,
      );

      if (!_sessionStillCurrent(session.epoch, session.userId)) return;
      if (_disposed || !mounted) return;

      final newSessionId = data['session_id'] as String?;
      if (newSessionId != null && newSessionId.isNotEmpty) {
        _sessionId = newSessionId;
      }

      setState(() {
        _messages.add((
          text: data['reply'] as String? ?? '',
          isUser: false,
          online: true,
          provider: data['provider'] as String?,
        ));
        _isSending = false;
        _error = null;
      });
    } on ApiException catch (error) {
      if (!_sessionStillCurrent(session.epoch, session.userId)) return;
      if (_disposed || !mounted) return;

      _auth.handleUserSessionApiFailure(session.epoch, error);

      // Session-not-found: clear the stored session so the next message
      // creates a fresh backend conversation instead of retrying a dead one.
      if (error.code == 'CHAT_SESSION_NOT_FOUND') {
        _sessionId = null;
      }

      // Do not automatically retry ambiguous POSTs. Show a localized error
      // and fall back to local guidance for this turn only.
      final localReply = _generateReply(trimmed, isAr);
      setState(() {
        _messages.add((text: localReply, isUser: false, online: false, provider: null));
        _isSending = false;
        _error = _errorMessage(error, isAr);
      });
    } catch (_) {
      if (!_sessionStillCurrent(session.epoch, session.userId)) return;
      if (_disposed || !mounted) return;

      final localReply = _generateReply(trimmed, isAr);
      setState(() {
        _messages.add((text: localReply, isUser: false, online: false, provider: null));
        _isSending = false;
        _error = _isAr
            ? 'تعذر الاتصال بالمساعد الذكي. يتم استخدام الإرشاد المحلي بدلاً منه.'
            : 'Could not reach the AI assistant. Using local guidance instead.';
      });
    } finally {
      if (!_disposed && mounted && _activeRequestEpoch == session.epoch) {
        setState(() => _isSending = false);
      }
    }
    _scrollToBottom();
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_disposed || !_scrollController.hasClients) return;
      _scrollController.animateTo(
        _scrollController.position.maxScrollExtent,
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOut,
      );
    });
  }

  String _errorMessage(ApiException error, bool isAr) {
    return AuthService.authErrorMessage(error.code, isAr: isAr);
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
                // Online/offline status banner
                if (!_onlineCapable)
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
                                ? 'أنت في وضع الضيف. الإرشادات محلية فقط، لا تُرسل إلى الخادم.'
                                : 'Guest mode. Local guidance only; nothing is sent to the server.',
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
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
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
                          child: Icon(Icons.error_outline_rounded, size: 17, color: AppColors.textSecondary),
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
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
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
                            child: Text(
                              msg.text,
                              style: TextStyle(
                                fontSize: 14,
                                height: 1.45,
                                color: msg.isUser ? Colors.white : AppColors.textPrimary,
                              ),
                            ),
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
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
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
                          valueColor: AlwaysStoppedAnimation(AppColors.primaryDark),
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
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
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
                            hintText: isAr ? 'اسأل عن هذا التشخيص...' : 'Ask about this diagnosis...',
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
                                    valueColor: AlwaysStoppedAnimation(Colors.white),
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
