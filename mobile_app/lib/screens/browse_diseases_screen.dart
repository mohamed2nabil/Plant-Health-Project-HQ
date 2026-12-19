import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/disease_info.dart';
import '../services/disease_info_service.dart';
import '../services/language_service.dart';
import '../utils/theme.dart';
import 'ai_assistant_screen.dart';

class BrowseDiseasesScreen extends StatefulWidget {
  const BrowseDiseasesScreen({super.key});

  @override
  State<BrowseDiseasesScreen> createState() => _BrowseDiseasesScreenState();
}

class _BrowseDiseasesScreenState extends State<BrowseDiseasesScreen> {
  final TextEditingController _searchController = TextEditingController();
  String _query = '';
  String? _selectedCropFilter;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final language = context.watch<LanguageService>().language;
    final isAr = language.isArabic;

    return Scaffold(
      backgroundColor: AppColors.backgroundCream,
      body: SafeArea(
        bottom: false,
        child: FutureBuilder<List<DiseaseInfo>>(
          future: DiseaseInfoService().getAllDiseases(language: language),
          builder: (context, snapshot) {
            final allDiseases = (snapshot.data ?? const <DiseaseInfo>[])
                .where((d) => d.id != 'invalid')
                .toList(growable: false);

            final filteredDiseases = allDiseases.where((d) {
              if (_selectedCropFilter != null &&
                  !d.crop.toLowerCase().contains(_selectedCropFilter!.toLowerCase())) {
                return false;
              }
              if (_query.isNotEmpty) {
                final q = _query.toLowerCase();
                return d.crop.toLowerCase().contains(q) ||
                    d.displayName.toLowerCase().contains(q) ||
                    d.diseaseName.toLowerCase().contains(q);
              }
              return true;
            }).toList();

            final commonConditions = allDiseases
                .where((d) => d.severity.toLowerCase() != 'none')
                .take(4)
                .toList();

            return ListView(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 28),
              children: [
                Text(
                  isAr ? 'استكشاف المحاصيل' : 'Explore Crops',
                  style: const TextStyle(
                    fontSize: 26,
                    fontWeight: FontWeight.w800,
                    color: AppColors.textPrimary,
                    letterSpacing: -0.5,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  isAr
                      ? 'تصفح الأدلة الإرشادية بدون إنترنت للمحاصيل الـ١٤ المدعومة و٣٨ حالة مرضية.'
                      : 'Browse offline guides for the 14 supported crops and 38 model classes.',
                  style: const TextStyle(
                    fontSize: 13.5,
                    color: AppColors.textSecondary,
                    height: 1.4,
                  ),
                ),
                const SizedBox(height: 16),

                // Search Bar
                TextField(
                  controller: _searchController,
                  onChanged: (val) => setState(() => _query = val.trim()),
                  decoration: InputDecoration(
                    hintText: isAr
                        ? 'ابحث عن محصول أو مرض...'
                        : 'Search supported crops or diseases...',
                    prefixIcon: const Icon(Icons.search_rounded, color: AppColors.textSecondary),
                    suffixIcon: (_query.isNotEmpty || _selectedCropFilter != null)
                        ? IconButton(
                            icon: const Icon(Icons.close_rounded, size: 18),
                            onPressed: () {
                              _searchController.clear();
                              setState(() {
                                _query = '';
                                _selectedCropFilter = null;
                              });
                            },
                          )
                        : null,
                  ),
                ),
                const SizedBox(height: 22),

                if (_query.isEmpty && _selectedCropFilter == null) ...[
                  Text(
                    isAr ? 'المدعومة في الإصدار الأول' : 'Supported in Version 1',
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 12),
                  _CropsGrid(
                    isAr: isAr,
                    onSelectCrop: (cropKey) {
                      setState(() => _selectedCropFilter = cropKey);
                    },
                  ),
                  const SizedBox(height: 24),
                  Text(
                    isAr ? 'أشهر إصابات الأوراق' : 'Common Leaf Conditions',
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 12),
                  if (snapshot.connectionState == ConnectionState.waiting)
                    const Center(
                      child: Padding(
                        padding: EdgeInsets.all(20),
                        child: CircularProgressIndicator(),
                      ),
                    )
                  else
                    for (final disease in commonConditions)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: _ConditionTile(
                          disease: disease,
                          isAr: isAr,
                          onTap: () => _openDetail(context, disease),
                        ),
                      ),
                  const SizedBox(height: 10),
                  // Unsupported Crops Notice
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: AppColors.cardSurface,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: AppColors.cardBorder),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Padding(
                          padding: EdgeInsets.only(top: 2),
                          child: Icon(
                            Icons.info_outline_rounded,
                            size: 18,
                            color: AppColors.textSecondary,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            isAr
                                ? 'المحاصيل الأخرى (مثل القمح أو الزيتون) غير مدعومة في الإصدار الأول. فحص نباتات غير مدعومة قد يعطي نتائج غير دقيقة.'
                                : 'Other crops (such as wheat or olive) are not supported in Version 1. Scanning unsupported plants may produce inaccurate results.',
                            style: const TextStyle(
                              fontSize: 12.5,
                              color: AppColors.textSecondary,
                              height: 1.4,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ] else ...[
                  // Filtered Results Header
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        _selectedCropFilter != null
                            ? '${isAr ? 'حالات' : 'Conditions for'} $_selectedCropFilter'
                            : (isAr ? 'نتائج البحث' : 'Search Results'),
                        style: const TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      TextButton(
                        onPressed: () {
                          _searchController.clear();
                          setState(() {
                            _query = '';
                            _selectedCropFilter = null;
                          });
                        },
                        child: Text(
                          isAr ? 'عرض الكل' : 'Show all',
                          style: const TextStyle(
                            color: AppColors.primaryEmerald,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  if (filteredDiseases.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 32),
                      child: Center(
                        child: Text(
                          isAr ? 'لا توجد نتائج مطابقة' : 'No matching conditions found',
                          style: const TextStyle(color: AppColors.textSecondary),
                        ),
                      ),
                    )
                  else
                    for (final disease in filteredDiseases)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: _ConditionTile(
                          disease: disease,
                          isAr: isAr,
                          onTap: () => _openDetail(context, disease),
                        ),
                      ),
                ],
              ],
            );
          },
        ),
      ),
    );
  }

  void _openDetail(BuildContext context, DiseaseInfo disease) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => DiseaseDetailScreen(diseaseInfo: disease),
      ),
    );
  }
}

class _CropsGrid extends StatelessWidget {
  const _CropsGrid({required this.isAr, required this.onSelectCrop});
  final bool isAr;
  final ValueChanged<String> onSelectCrop;

  @override
  Widget build(BuildContext context) {
    final crops = [
      (
        filterKey: 'Tomato',
        name: isAr ? 'الطماطم' : 'Tomato',
        sub: isAr ? '٩ أمراض · سليم' : '9 diseases · Healthy',
        icon: Icons.local_florist_outlined,
        tint: const Color(0xFFD94F4F),
      ),
      (
        filterKey: 'Potato',
        name: isAr ? 'البطاطس' : 'Potato',
        sub: isAr ? 'مرضان · سليم' : '2 diseases · Healthy',
        icon: Icons.spa_outlined,
        tint: const Color(0xFFB5833E),
      ),
      (
        filterKey: 'Pepper',
        name: isAr ? 'الفلفل الحلو' : 'Bell Pepper',
        sub: isAr ? 'مرض واحد · سليم' : '1 disease · Healthy',
        icon: Icons.eco_outlined,
        tint: const Color(0xFF1D6B4F),
      ),
      (
        filterKey: 'Grape',
        name: isAr ? 'العنب' : 'Grape',
        sub: isAr ? '٣ أمراض · سليم' : '3 diseases · Healthy',
        icon: Icons.grass_outlined,
        tint: const Color(0xFF6B4E9B),
      ),
      (
        filterKey: 'Apple',
        name: isAr ? 'التفاح' : 'Apple',
        sub: isAr ? '٣ أمراض · سليم' : '3 diseases · Healthy',
        icon: Icons.apple_outlined,
        tint: const Color(0xFF8E44AD),
      ),
      (
        filterKey: 'Blueberry',
        name: isAr ? 'التوت الأزرق' : 'Blueberry',
        sub: isAr ? 'سليم' : 'Healthy',
        icon: Icons.local_florist_outlined,
        tint: const Color(0xFF4A235A),
      ),
      (
        filterKey: 'Cherry',
        name: isAr ? 'الكرز' : 'Cherry',
        sub: isAr ? 'مرض واحد · سليم' : '1 disease · Healthy',
        icon: Icons.local_florist_outlined,
        tint: const Color(0xFFC62828),
      ),
      (
        filterKey: 'Corn',
        name: isAr ? 'الذرة' : 'Corn',
        sub: isAr ? '٣ أمراض · سليم' : '3 diseases · Healthy',
        icon: Icons.grain_outlined,
        tint: const Color(0xFFF9A825),
      ),
      (
        filterKey: 'Orange',
        name: isAr ? 'البرتقال' : 'Orange',
        sub: isAr ? 'مرض واحد' : '1 disease',
        icon: Icons.local_florist_outlined,
        tint: const Color(0xFFF57C00),
      ),
      (
        filterKey: 'Peach',
        name: isAr ? 'الخوخ' : 'Peach',
        sub: isAr ? 'مرض واحد · سليم' : '1 disease · Healthy',
        icon: Icons.local_florist_outlined,
        tint: const Color(0xFFFB8C00),
      ),
      (
        filterKey: 'Raspberry',
        name: isAr ? 'التوت الأحمر' : 'Raspberry',
        sub: isAr ? 'سليم' : 'Healthy',
        icon: Icons.local_florist_outlined,
        tint: const Color(0xFFAD1457),
      ),
      (
        filterKey: 'Soybean',
        name: isAr ? 'فول الصويا' : 'Soybean',
        sub: isAr ? 'سليم' : 'Healthy',
        icon: Icons.grain_outlined,
        tint: const Color(0xFF33691E),
      ),
      (
        filterKey: 'Squash',
        name: isAr ? 'اليقطين' : 'Squash',
        sub: isAr ? 'مرض واحد' : '1 disease',
        icon: Icons.local_florist_outlined,
        tint: const Color(0xFFF57F17),
      ),
      (
        filterKey: 'Strawberry',
        name: isAr ? 'الفراولة' : 'Strawberry',
        sub: isAr ? 'مرض واحد · سليم' : '1 disease · Healthy',
        icon: Icons.local_florist_outlined,
        tint: const Color(0xFFD81B60),
      ),
    ];

    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: crops.length,
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        mainAxisSpacing: 12,
        crossAxisSpacing: 12,
        childAspectRatio: 1.12,
      ),
      itemBuilder: (context, index) {
        final crop = crops[index];
        return InkWell(
          onTap: () => onSelectCrop(crop.filterKey),
          borderRadius: BorderRadius.circular(18),
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: AppColors.cardSurface,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: AppColors.cardBorder),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: crop.tint.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(crop.icon, color: crop.tint, size: 24),
                ),
                Flexible(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        crop.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        crop.sub,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: AppColors.primaryEmerald,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _ConditionTile extends StatelessWidget {
  const _ConditionTile({
    required this.disease,
    required this.isAr,
    required this.onTap,
  });

  final DiseaseInfo disease;
  final bool isAr;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isHealthy = disease.severity.toLowerCase() == 'none';

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        decoration: BoxDecoration(
          color: AppColors.cardSurface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppColors.cardBorder),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${disease.crop} · ${disease.displayName}',
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    isHealthy
                        ? (isAr ? 'حالة سليمة · أوراق طبيعية' : 'Healthy foliage · Normal leaf')
                        : (disease.description.isNotEmpty
                            ? disease.description
                            : disease.severity),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12.5,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            const Icon(Icons.chevron_right_rounded, color: AppColors.textSecondary),
          ],
        ),
      ),
    );
  }
}

class DiseaseDetailScreen extends StatelessWidget {
  const DiseaseDetailScreen({super.key, required this.diseaseInfo});

  final DiseaseInfo diseaseInfo;

  @override
  Widget build(BuildContext context) {
    final isAr = context.watch<LanguageService>().language.isArabic;
    final preventionItems = <String>[
      ...diseaseInfo.culturalControl,
      ...diseaseInfo.preventionTips,
      ...diseaseInfo.recommendations,
    ];

    return Scaffold(
      backgroundColor: AppColors.backgroundCream,
      appBar: AppBar(
        title: Text(
          diseaseInfo.displayName,
          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 18),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
        children: [
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: AppColors.cardSurface,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: AppColors.cardBorder),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${isAr ? 'المحصول:' : 'Affected Crop:'} ${diseaseInfo.crop}',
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
                    fontSize: 22,
                    fontWeight: FontWeight.w800,
                    color: AppColors.textPrimary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          if (diseaseInfo.description.isNotEmpty)
            _GuideCard(
              icon: Icons.info_outline_rounded,
              iconColor: AppColors.primaryDark,
              title: isAr ? 'نظرة عامة' : 'Overview',
              body: diseaseInfo.description,
            ),
          if (diseaseInfo.symptoms.isNotEmpty) ...[
            const SizedBox(height: 12),
            _GuideCard(
              icon: Icons.visibility_outlined,
              iconColor: AppColors.diseaseText,
              title: isAr ? 'الأعراض الشائعة' : 'Common Symptoms',
              bullets: diseaseInfo.symptoms,
            ),
          ],
          if (diseaseInfo.spread.isNotEmpty || diseaseInfo.favorableConditions.isNotEmpty) ...[
            const SizedBox(height: 12),
            _GuideCard(
              icon: Icons.water_drop_outlined,
              iconColor: const Color(0xFF9A6700),
              title: isAr ? 'الأسباب والانتشار' : 'Causes & Spread',
              body: diseaseInfo.spread.isNotEmpty ? diseaseInfo.spread : null,
              bullets: diseaseInfo.spread.isEmpty ? diseaseInfo.favorableConditions : null,
            ),
          ],
          if (preventionItems.isNotEmpty) ...[
            const SizedBox(height: 12),
            _GuideCard(
              icon: Icons.shield_outlined,
              iconColor: AppColors.primaryEmerald,
              title: isAr ? 'الوقاية والإدارة' : 'Prevention & Management',
              bullets: preventionItems,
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
              isAr ? 'اسأل المساعد الذكي عن هذه الحالة' : 'Ask AI Assistant About This Disease',
            ),
          ),
        ],
      ),
    );
  }
}

class _GuideCard extends StatelessWidget {
  const _GuideCard({
    required this.icon,
    required this.iconColor,
    required this.title,
    this.body,
    this.bullets,
  });

  final IconData icon;
  final Color iconColor;
  final String title;
  final String? body;
  final List<String>? bullets;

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
        ],
      ),
    );
  }
}