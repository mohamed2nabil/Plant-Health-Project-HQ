import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/disease_info.dart';
import '../models/scan_record.dart';
import '../services/database_service.dart';
import '../services/disease_info_service.dart';
import '../services/language_service.dart';
import '../utils/theme.dart';
import '../widgets/scan_image_view.dart';

class HistoryScreen extends StatefulWidget {
  const HistoryScreen({super.key});

  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  late Future<List<ScanRecord>> _scansFuture;
  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';
  String _selectedFilter = 'all'; // all, disease, healthy, tomato

  @override
  void initState() {
    super.initState();
    _loadScans();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _loadScans() {
    _scansFuture = DatabaseService().getAllScans();
  }

  Future<void> _refreshScans() async {
    setState(_loadScans);
    await _scansFuture;
  }

  Future<void> _deleteScan(ScanRecord scan, bool isAr) async {
    final id = scan.id;
    if (id == null) return;

    try {
      await DatabaseService().deleteScan(id);
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('${isAr ? 'حدث خطأ أثناء الحذف' : 'Failed to delete'}: $error')),
      );
      return;
    }
    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(isAr ? 'تم حذف الفحص من السجل' : 'Scan removed from history'),
        behavior: SnackBarBehavior.floating,
      ),
    );
    setState(_loadScans);
  }

  List<ScanRecord> _applyFilters(List<ScanRecord> scans) {
    return scans.where((scan) {
      final isHealthy = scan.diseaseName.toLowerCase().contains('healthy');

      if (_selectedFilter == 'disease' && isHealthy) return false;
      if (_selectedFilter == 'healthy' && !isHealthy) return false;
      if (_selectedFilter == 'tomato' && !scan.cropName.toLowerCase().contains('tomato')) {
        return false;
      }

      if (_searchQuery.isNotEmpty) {
        final q = _searchQuery.toLowerCase();
        final matchCrop = scan.cropName.toLowerCase().contains(q);
        final matchDisease = scan.diseaseName.toLowerCase().contains(q);
        if (!matchCrop && !matchDisease) return false;
      }
      return true;
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final language = context.watch<LanguageService>().language;
    final isAr = language.isArabic;

    return Scaffold(
      backgroundColor: AppColors.backgroundCream,
      body: SafeArea(
        bottom: false,
        child: FutureBuilder<List<ScanRecord>>(
          future: _scansFuture,
          builder: (context, snapshot) {
            final allScans = snapshot.data ?? const <ScanRecord>[];
            final filteredScans = _applyFilters(allScans);

            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Top Header + Badge
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: Text(
                              isAr ? 'سجل الفحوصات' : 'Scan History',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 26,
                                fontWeight: FontWeight.w800,
                                color: AppColors.textPrimary,
                                letterSpacing: -0.5,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                            decoration: BoxDecoration(
                              color: AppColors.healthyBg,
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Text(
                              isAr
                                  ? '${allScans.length} فحوصات'
                                  : '${allScans.length} ${allScans.length == 1 ? 'scan' : 'scans'}',
                              style: const TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                                color: AppColors.primaryEmerald,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        isAr ? 'محفوظة محلياً على هذا الجهاز' : 'Saved locally on this device',
                        style: const TextStyle(
                          fontSize: 13.5,
                          color: AppColors.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 14),
                      // Search Field
                      TextField(
                        controller: _searchController,
                        onChanged: (val) => setState(() => _searchQuery = val.trim()),
                        decoration: InputDecoration(
                          hintText: isAr
                              ? 'ابحث باسم المحصول أو المرض...'
                              : 'Filter by crop or condition...',
                          prefixIcon: const Icon(Icons.search_rounded, color: AppColors.textSecondary),
                          suffixIcon: _searchQuery.isNotEmpty
                              ? IconButton(
                                  icon: const Icon(Icons.close_rounded, size: 18),
                                  onPressed: () {
                                    _searchController.clear();
                                    setState(() => _searchQuery = '');
                                  },
                                )
                              : null,
                        ),
                      ),
                      const SizedBox(height: 12),
                      // Filter Chips Row
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: [
                            _FilterPill(
                              label: isAr ? 'الكل' : 'All',
                              selected: _selectedFilter == 'all',
                              onTap: () => setState(() => _selectedFilter = 'all'),
                            ),
                            const SizedBox(width: 8),
                            _FilterPill(
                              label: isAr ? 'مصاب' : 'Disease',
                              selected: _selectedFilter == 'disease',
                              onTap: () => setState(() => _selectedFilter = 'disease'),
                            ),
                            const SizedBox(width: 8),
                            _FilterPill(
                              label: isAr ? 'سليم' : 'Healthy',
                              selected: _selectedFilter == 'healthy',
                              onTap: () => setState(() => _selectedFilter = 'healthy'),
                            ),
                            const SizedBox(width: 8),
                            _FilterPill(
                              label: isAr ? 'طماطم' : 'Tomato',
                              selected: _selectedFilter == 'tomato',
                              onTap: () => setState(() => _selectedFilter = 'tomato'),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),

                // Body List
                Expanded(
                  child: snapshot.connectionState == ConnectionState.waiting
                      ? const Center(child: CircularProgressIndicator())
                      : allScans.isEmpty
                          ? _EmptyHistoryState(isAr: isAr)
                          : filteredScans.isEmpty
                              ? Center(
                                  child: Text(
                                    isAr ? 'لا توجد نتائج مطابقة للبحث' : 'No matching scans found',
                                    style: const TextStyle(color: AppColors.textSecondary),
                                  ),
                                )
                              : RefreshIndicator(
                                  onRefresh: _refreshScans,
                                  child: ListView.separated(
                                    padding: const EdgeInsets.fromLTRB(20, 4, 20, 28),
                                    itemCount: filteredScans.length,
                                    separatorBuilder: (_, _) => const SizedBox(height: 12),
                                    itemBuilder: (context, index) {
                                      final scan = filteredScans[index];
                                      return _HistoryCardTile(
                                        scan: scan,
                                        language: language,
                                        isAr: isAr,
                                        onDelete: () => _deleteScan(scan, isAr),
                                      );
                                    },
                                  ),
                                ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _FilterPill extends StatelessWidget {
  const _FilterPill({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(20),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        decoration: BoxDecoration(
          color: selected ? AppColors.primaryDark : AppColors.cardSurface,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: selected ? AppColors.primaryDark : AppColors.cardBorder,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w700,
            color: selected ? Colors.white : AppColors.textPrimary,
          ),
        ),
      ),
    );
  }
}

class _HistoryCardTile extends StatelessWidget {
  const _HistoryCardTile({
    required this.scan,
    required this.language,
    required this.isAr,
    required this.onDelete,
  });

  final ScanRecord scan;
  final AppLanguage language;
  final bool isAr;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<DiseaseInfo>(
      future: scan.diseaseId == null
          ? DiseaseInfoService().findByPredictionLabel(scan.diseaseName, language: language)
          : DiseaseInfoService().findById(scan.diseaseId!, language: language),
      builder: (context, snapshot) {
        final disease = snapshot.data ??
            DiseaseInfo.fallback(scan.diseaseName, language: language);
        final isHealthy = scan.diseaseName.toLowerCase().contains('healthy') ||
            disease.severity.toLowerCase() == 'none';

        return Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: AppColors.cardSurface,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: AppColors.cardBorder),
          ),
          child: Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(14),
                child: SizedBox(
                  width: 68,
                  height: 68,
                  child: ScanImageView(
                    imageBytes: scan.imageBytes,
                    imagePath: scan.imagePath,
                    fit: BoxFit.cover,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${disease.crop} · ${disease.displayName}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: isHealthy ? AppColors.healthyBg : AppColors.diseaseBg,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            isHealthy
                                ? Icons.check_circle_outline_rounded
                                : Icons.warning_amber_rounded,
                            size: 13,
                            color: isHealthy ? AppColors.primaryDark : AppColors.diseaseText,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            isHealthy
                                ? (isAr ? 'ورقة سليمة' : 'Healthy Leaf')
                                : (isAr ? 'اشتباه مرض' : 'Disease Detected'),
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                              color: isHealthy ? AppColors.primaryDark : AppColors.diseaseText,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      _formatDateTime(scan.timestamp),
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: isAr ? 'حذف' : 'Delete',
                onPressed: onDelete,
                icon: const Icon(Icons.delete_outline_rounded, color: AppColors.textSecondary),
              ),
            ],
          ),
        );
      },
    );
  }

  String _formatDateTime(DateTime dt) {
    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    final hh = dt.hour.toString().padLeft(2, '0');
    final mm = dt.minute.toString().padLeft(2, '0');
    return '${months[dt.month - 1]} ${dt.day}, ${dt.year} · $hh:$mm';
  }
}

class _EmptyHistoryState extends StatelessWidget {
  const _EmptyHistoryState({required this.isAr});
  final bool isAr;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Container(
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            color: AppColors.cardSurface,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: AppColors.cardBorder),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 52,
                height: 52,
                decoration: const BoxDecoration(
                  color: AppColors.healthyBg,
                  shape: BoxShape.circle,
                ),
                child: const Icon(Icons.history_rounded, color: AppColors.primaryDark, size: 26),
              ),
              const SizedBox(height: 14),
              Text(
                isAr ? 'لا توجد فحوصات محفوظة بعد' : 'No Saved Scans Yet',
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                isAr
                    ? 'الفحوصات المكتملة تُحفظ محلياً على هاتفك للرجوع إليها بسرعة.'
                    : 'Completed leaf checks are saved locally on your phone for quick review.',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 13.5,
                  color: AppColors.textSecondary,
                  height: 1.4,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}