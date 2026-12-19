import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/disease_info.dart';
import '../models/prediction.dart';
import '../services/app_localizations.dart';
import '../services/disease_info_service.dart';
import '../services/language_service.dart';
import '../services/report_service.dart';
import '../utils/theme.dart';
import '../widgets/scan_image_view.dart';
import 'ai_assistant_screen.dart';
import 'browse_diseases_screen.dart';

class ResultScreen extends StatefulWidget {
  const ResultScreen({
    super.key,
    required this.imageBytes,
    this.imagePath,
    required this.predictions,
    this.timestamp,
  });

  final Uint8List imageBytes;
  final String? imagePath;
  final List<Prediction> predictions;
  final DateTime? timestamp;

  @override
  State<ResultScreen> createState() => _ResultScreenState();
}

class _ResultScreenState extends State<ResultScreen> {
  AppLanguage? _loadedLanguage;
  Future<DiseaseInfo>? _diseaseInfoFuture;
  bool _isExporting = false;

  Future<DiseaseInfo>? _futureForLanguage(AppLanguage language) {
    final topPrediction = widget.predictions.isEmpty ? null : widget.predictions.first;
    if (topPrediction == null) return null;

    if (_loadedLanguage != language || _diseaseInfoFuture == null) {
      _loadedLanguage = language;
      _diseaseInfoFuture = DiseaseInfoService().findByPredictionLabel(
        topPrediction.label,
        language: language,
      );
    }
    return _diseaseInfoFuture;
  }

  Future<void> _exportReport(Prediction prediction) async {
    if (_isExporting) return;
    setState(() => _isExporting = true);
    try {
      final language = context.read<LanguageService>().language;
      final diseaseInfo = await DiseaseInfoService().findByPredictionLabel(
        prediction.label,
        language: language,
      );
      await ReportService().shareScanReport(
        imageBytes: widget.imageBytes,
        prediction: prediction,
        diseaseInfo: diseaseInfo,
        language: language,
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            AppLocalizations.read(context).text('export_failed', values: {'error': '$error'}),
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _isExporting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final topPrediction = widget.predictions.isEmpty ? null : widget.predictions.first;
    final language = context.watch<LanguageService>().language;
    final isAr = language.isArabic;
    final diseaseInfoFuture = _futureForLanguage(language);

    return Scaffold(
      backgroundColor: AppColors.backgroundCream,
      appBar: AppBar(
        title: Text(
          isAr ? 'نتيجة الفحص' : 'Scan Result',
          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 18),
        ),
        actions: [
          if (topPrediction != null)
            IconButton(
              tooltip: isAr ? 'تصدير تقرير PDF' : 'Export PDF Report',
              onPressed: _isExporting ? null : () => _exportReport(topPrediction),
              icon: _isExporting
                  ? const SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.picture_as_pdf_outlined),
            ),
        ],
      ),
      body: topPrediction == null
          ? Center(
              child: Text(isAr ? 'لا توجد توقعات متاحة' : 'No predictions available'),
            )
          : FutureBuilder<DiseaseInfo>(
              future: diseaseInfoFuture,
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const Center(child: CircularProgressIndicator());
                }

                final diseaseInfo = snapshot.data ??
                    DiseaseInfo.fallback(topPrediction.label, language: language);

                final isHealthy = topPrediction.label.toLowerCase().contains('healthy') ||
                    diseaseInfo.severity.toLowerCase() == 'none';

                if (isHealthy) {
                  return _HealthyResultView(
                    imageBytes: widget.imageBytes,
                    imagePath: widget.imagePath,
                    prediction: topPrediction,
                    diseaseInfo: diseaseInfo,
                    isAr: isAr,
                    timestamp: widget.timestamp,
                  );
                }

                return _DiseaseResultView(
                  imageBytes: widget.imageBytes,
                  imagePath: widget.imagePath,
                  predictions: widget.predictions,
                  topPrediction: topPrediction,
                  diseaseInfo: diseaseInfo,
                  isAr: isAr,
                  timestamp: widget.timestamp,
                );
              },
            ),
    );
  }
}

class _HealthyResultView extends StatelessWidget {
  const _HealthyResultView({
    required this.imageBytes,
    this.imagePath,
    required this.prediction,
    required this.diseaseInfo,
    required this.isAr,
    this.timestamp,
  });

  final Uint8List imageBytes;
  final String? imagePath;
  final Prediction prediction;
  final DiseaseInfo diseaseInfo;
  final bool isAr;
  final DateTime? timestamp;

  @override
  Widget build(BuildContext context) {
    final resultTime = timestamp ?? DateTime.now();
    final timeStr =
        '${_resultDateLabel(resultTime, isAr: isAr)} · ${_twoDigits(resultTime.hour)}:${_twoDigits(resultTime.minute)}';

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            decoration: BoxDecoration(
              color: AppColors.cardSurface,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: AppColors.cardBorder),
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                AspectRatio(
                  aspectRatio: 1.25,
                  child: ScanImageView(
                    imageBytes: imageBytes,
                    imagePath: imagePath,
                    fit: BoxFit.cover,
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  color: AppColors.backgroundCream,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        diseaseInfo.crop,
                        style: const TextStyle(
                          fontStyle: FontStyle.italic,
                          fontWeight: FontWeight.w600,
                          fontSize: 13,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      Text(
                        timeStr,
                        style: const TextStyle(
                          fontSize: 12.5,
                          color: AppColors.textSecondary,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              color: AppColors.healthyBg,
              borderRadius: BorderRadius.circular(20),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.check_circle_outline_rounded, size: 16, color: AppColors.primaryDark),
                const SizedBox(width: 6),
                Text(
                  isAr ? 'أوراق سليمة' : 'Healthy Foliage',
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: AppColors.primaryDark,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Text(
            isAr ? 'لا توجد علامات مرضية' : 'No Disease Signs',
            style: const TextStyle(
              fontSize: 30,
              fontWeight: FontWeight.w800,
              color: AppColors.textPrimary,
              height: 1.15,
            ),
          ),
          const SizedBox(height: 10),
          Text(
            isAr
                ? 'يبدو سطح الورقة متوافقاً مع أوراق ${diseaseInfo.crop} السليمة. استمر في الري المنتظم والفحص الدوري.'
                : 'The leaf surface appears consistent with healthy ${diseaseInfo.crop} foliage. Continue routine watering and periodic visual checks.',
            style: const TextStyle(
              fontSize: 14.5,
              color: AppColors.textSecondary,
              height: 1.5,
            ),
          ),
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 18),
            child: Divider(color: AppColors.cardBorder, height: 1),
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                isAr ? 'مؤشر التطابق البصري' : 'VISUAL MATCH INDEX',
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.6,
                  color: AppColors.textPrimary,
                ),
              ),
              Text(
                prediction.confidence.toStringAsFixed(2),
                style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                  color: AppColors.primaryDark,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: LinearProgressIndicator(
              value: prediction.confidence.clamp(0.0, 1.0),
              minHeight: 7,
              backgroundColor: AppColors.cardBorder,
              color: AppColors.primaryDark,
            ),
          ),
          const SizedBox(height: 10),
          Text(
            isAr
                ? 'تقييم أولي على الجهاز. افحص الأوراق السفلية دورياً لاكتشاف أي علامات إجهاد مبكرة.'
                : 'Preliminary on-device assessment. Inspect lower leaves periodically for early signs of stress.',
            style: const TextStyle(
              fontSize: 12.5,
              color: AppColors.textSecondary,
              height: 1.4,
            ),
          ),
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 18),
            child: Divider(color: AppColors.cardBorder, height: 1),
          ),
          FilledButton.icon(
            onPressed: () => Navigator.of(context).pop(),
            icon: const Icon(Icons.camera_alt_outlined, size: 20),
            label: Text(isAr ? 'فحص ورقة أخرى' : 'Scan Another Leaf'),
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute<void>(builder: (_) => const BrowseDiseasesScreen()),
              );
            },
            icon: const Icon(Icons.eco_outlined, size: 20),
            label: Text(
              isAr ? 'استكشاف دليل ${diseaseInfo.crop}' : 'Explore ${diseaseInfo.crop} Guide',
            ),
          ),
        ],
      ),
    );
  }
}

class _DiseaseResultView extends StatelessWidget {
  const _DiseaseResultView({
    required this.imageBytes,
    this.imagePath,
    required this.predictions,
    required this.topPrediction,
    required this.diseaseInfo,
    required this.isAr,
    this.timestamp,
  });

  final Uint8List imageBytes;
  final String? imagePath;
  final List<Prediction> predictions;
  final Prediction topPrediction;
  final DiseaseInfo diseaseInfo;
  final bool isAr;
  final DateTime? timestamp;

  String _cleanLabel(String raw) {
    if (raw.contains('___')) {
      final parts = raw.split('___');
      final crop = parts.first.replaceAll('_', ' ');
      final dis = parts.last.replaceAll('_', ' ');
      return '$crop · $dis';
    }
    return raw.replaceAll('_', ' ');
  }

  @override
  Widget build(BuildContext context) {
    final resultTime = timestamp ?? DateTime.now();
    final timeStr =
        '${_resultDateLabel(resultTime, isAr: isAr)}, ${_twoDigits(resultTime.hour)}:${_twoDigits(resultTime.minute)}';

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Main Detection Card
          Container(
            decoration: BoxDecoration(
              color: AppColors.cardSurface,
              borderRadius: BorderRadius.circular(22),
              border: Border.all(color: AppColors.cardBorder),
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AspectRatio(
                  aspectRatio: 1.35,
                  child: ScanImageView(
                    imageBytes: imageBytes,
                    imagePath: imagePath,
                    fit: BoxFit.cover,
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                            decoration: BoxDecoration(
                              color: AppColors.diseaseBg,
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(
                                  Icons.warning_amber_rounded,
                                  size: 15,
                                  color: AppColors.diseaseText,
                                ),
                                const SizedBox(width: 5),
                                Text(
                                  isAr ? 'اشتباه إصابة مرضية' : 'Disease Detected',
                                  style: const TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.diseaseText,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Text(
                            timeStr,
                            style: const TextStyle(
                              fontSize: 12,
                              color: AppColors.textSecondary,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Text(
                        '${isAr ? 'المحصول:' : 'Crop:'} ${diseaseInfo.crop}',
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: AppColors.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        diseaseInfo.displayName,
                        style: const TextStyle(
                          fontSize: 24,
                          fontWeight: FontWeight.w800,
                          color: AppColors.textPrimary,
                          height: 1.2,
                        ),
                      ),
                      const SizedBox(height: 14),
                      // Model Match Score Box
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: AppColors.backgroundCream,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: AppColors.cardBorder),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  isAr ? 'نسبة تطابق النموذج' : 'Model Match Score',
                                  style: const TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.textPrimary,
                                  ),
                                ),
                                Text(
                                  topPrediction.confidence.toStringAsFixed(2),
                                  style: const TextStyle(
                                    fontSize: 18,
                                    fontWeight: FontWeight.w800,
                                    color: AppColors.primaryDark,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            ClipRRect(
                              borderRadius: BorderRadius.circular(6),
                              child: LinearProgressIndicator(
                                value: topPrediction.confidence.clamp(0.0, 1.0),
                                minHeight: 7,
                                backgroundColor: AppColors.cardBorder,
                                color: AppColors.primaryDark,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              isAr
                                  ? 'يعكس التشابه البصري من النموذج المحلي، ولا يُعد تشخيصاً زراعياً نهائياً.'
                                  : 'Reflects visual pattern similarity from the on-device model, not a guaranteed agricultural diagnosis.',
                              style: const TextStyle(
                                fontSize: 11.5,
                                color: AppColors.textSecondary,
                                height: 1.35,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          // Top Model Predictions Card
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: AppColors.cardSurface,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: AppColors.cardBorder),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  isAr ? 'أعلى توقعات النموذج' : 'Top Model Predictions',
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: AppColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 10),
                for (int i = 0; i < predictions.take(3).length; i++) ...[
                  if (i > 0) const Divider(color: AppColors.cardBorder, height: 16),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Text(
                          _cleanLabel(predictions[i].label),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: i == 0 ? FontWeight.w700 : FontWeight.w500,
                            color: AppColors.textPrimary,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        predictions[i].confidence.toStringAsFixed(2),
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: i == 0 ? FontWeight.w800 : FontWeight.w600,
                          color: i == 0 ? AppColors.primaryDark : AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 18),
          // Action Buttons
          FilledButton.icon(
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => DiseaseDetailsScreen(
                    imageBytes: imageBytes,
                    imagePath: imagePath,
                    diseaseInfo: diseaseInfo,
                  ),
                ),
              );
            },
            icon: const Icon(Icons.menu_book_outlined, size: 20),
            label: Text(isAr ? 'عرض تفاصيل المرض' : 'View Disease Details'),
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => AiAssistantScreen(
                    cropName: diseaseInfo.crop,
                    diseaseName: diseaseInfo.displayName,
                    diseaseInfo: diseaseInfo,
                    diseaseInfoLanguage: isAr
                        ? AppLanguage.arabic
                        : AppLanguage.english,
                    confidence: topPrediction.confidence,
                    topPredictions: predictions,
                  ),
                ),
              );
            },
            icon: const Icon(Icons.smart_toy_outlined, size: 20),
            label: Text(isAr ? 'اسأل المساعد الذكي' : 'Ask AI Assistant'),
          ),
          const SizedBox(height: 6),
          TextButton.icon(
            onPressed: () => Navigator.of(context).pop(),
            icon: const Icon(Icons.camera_alt_outlined, size: 19, color: AppColors.primaryEmerald),
            label: Text(
              isAr ? 'فحص ورقة أخرى' : 'Scan Another Leaf',
              style: const TextStyle(
                color: AppColors.primaryEmerald,
                fontWeight: FontWeight.w700,
                fontSize: 14.5,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class DiseaseDetailsScreen extends StatelessWidget {
  const DiseaseDetailsScreen({
    super.key,
    required this.imageBytes,
    this.imagePath,
    required this.diseaseInfo,
  });

  final Uint8List imageBytes;
  final String? imagePath;
  final DiseaseInfo diseaseInfo;

  @override
  Widget build(BuildContext context) {
    final isAr = context.watch<LanguageService>().language.isArabic;

    final preventionItems = <String>[
      ...diseaseInfo.culturalControl,
      ...diseaseInfo.preventionTips,
      ...diseaseInfo.biologicalControl,
    ];

    return Scaffold(
      backgroundColor: AppColors.backgroundCream,
      appBar: AppBar(
        title: Text(
          isAr ? 'تفاصيل المرض' : 'Disease Details',
          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 18),
        ),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Header Card with Leaf Image
            Container(
              decoration: BoxDecoration(
                color: AppColors.cardSurface,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: AppColors.cardBorder),
              ),
              clipBehavior: Clip.antiAlias,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  AspectRatio(
                    aspectRatio: 1.5,
                    child: ScanImageView(
                      imageBytes: imageBytes,
                      imagePath: imagePath,
                      fit: BoxFit.cover,
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${isAr ? 'المحصول المصاب:' : 'Affected Crop:'} ${diseaseInfo.crop}',
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: AppColors.primaryEmerald,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          diseaseInfo.displayName,
                          style: const TextStyle(
                            fontSize: 23,
                            fontWeight: FontWeight.w800,
                            color: AppColors.textPrimary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            if (diseaseInfo.description.isNotEmpty)
              _DetailCard(
                icon: Icons.info_outline_rounded,
                iconColor: AppColors.primaryDark,
                title: isAr ? 'نظرة عامة' : 'Overview',
                body: diseaseInfo.description,
              ),
            if (diseaseInfo.symptoms.isNotEmpty) ...[
              const SizedBox(height: 12),
              _DetailCard(
                icon: Icons.visibility_outlined,
                iconColor: AppColors.diseaseText,
                title: isAr ? 'الأعراض الشائعة' : 'Common Symptoms',
                bullets: diseaseInfo.symptoms,
              ),
            ],
            if (diseaseInfo.spread.isNotEmpty || diseaseInfo.favorableConditions.isNotEmpty) ...[
              const SizedBox(height: 12),
              _DetailCard(
                icon: Icons.water_drop_outlined,
                iconColor: const Color(0xFF9A6700),
                title: isAr ? 'الأسباب والانتشار' : 'Causes & Spread',
                body: diseaseInfo.spread.isNotEmpty ? diseaseInfo.spread : null,
                bullets: diseaseInfo.spread.isEmpty ? diseaseInfo.favorableConditions : null,
              ),
            ],
            if (preventionItems.isNotEmpty) ...[
              const SizedBox(height: 12),
              _DetailCard(
                icon: Icons.shield_outlined,
                iconColor: AppColors.primaryEmerald,
                title: isAr ? 'الوقاية والإدارة' : 'Prevention & Management',
                bullets: preventionItems,
                footerNote: isAr
                    ? 'استشر مهندساً زراعياً محلياً قبل استخدام أي مبيدات كيميائية.'
                    : 'Consult a local agricultural extension officer before applying chemical treatments.',
              ),
            ],
            const SizedBox(height: 18),
            FilledButton.icon(
              onPressed: () {
                Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => AiAssistantScreen(
                      cropName: diseaseInfo.crop,
                      diseaseName: diseaseInfo.displayName,
                      diseaseInfo: diseaseInfo,
                      diseaseInfoLanguage: isAr
                          ? AppLanguage.arabic
                          : AppLanguage.english,
                    ),
                  ),
                );
              },
              icon: const Icon(Icons.smart_toy_outlined, size: 20),
              label: Text(
                isAr ? 'اسأل المساعد الذكي عن هذا المرض' : 'Ask AI Assistant About This Disease',
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DetailCard extends StatelessWidget {
  const _DetailCard({
    required this.icon,
    required this.iconColor,
    required this.title,
    this.body,
    this.bullets,
    this.footerNote,
  });

  final IconData icon;
  final Color iconColor;
  final String title;
  final String? body;
  final List<String>? bullets;
  final String? footerNote;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.cardSurface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.cardBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 20, color: iconColor),
              const SizedBox(width: 8),
              Text(
                title,
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  color: AppColors.textPrimary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (body != null)
            Text(
              body!,
              style: const TextStyle(
                fontSize: 14,
                color: AppColors.textSecondary,
                height: 1.45,
              ),
            ),
          if (bullets != null)
            for (final item in bullets!)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(
                  item,
                  style: const TextStyle(
                    fontSize: 14,
                    color: AppColors.textSecondary,
                    height: 1.4,
                  ),
                ),
              ),
          if (footerNote != null) ...[
            const Divider(color: AppColors.cardBorder, height: 20),
            Text(
              footerNote!,
              style: const TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: AppColors.textPrimary,
                height: 1.35,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

String _twoDigits(int value) => value.toString().padLeft(2, '0');

String _resultDateLabel(DateTime timestamp, {required bool isAr}) {
  final now = DateTime.now();
  final isToday =
      timestamp.year == now.year &&
      timestamp.month == now.month &&
      timestamp.day == now.day;
  if (isToday) {
    return isAr ? 'اليوم' : 'Today';
  }

  const months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  final month = months[timestamp.month - 1];
  return isAr
      ? '${timestamp.day} $month ${timestamp.year}'
      : '$month ${timestamp.day}, ${timestamp.year}';
}
