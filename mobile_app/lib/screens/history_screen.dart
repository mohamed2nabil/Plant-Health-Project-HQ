import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/disease_info.dart';
import '../models/prediction.dart';
import '../models/scan_record.dart';
import 'result_screen.dart';
import '../services/auth_service.dart';
import '../services/disease_info_service.dart';
import '../services/language_service.dart';
import '../services/scan_sync_service.dart';
import '../utils/theme.dart';
import '../widgets/scan_image_view.dart';

class HistoryScreen extends StatefulWidget {
  const HistoryScreen({super.key});

  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  Future<ScopedScansLoad> _scansFuture = Future<ScopedScansLoad>.value(
    const ScopedScansLoad(),
  );
  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';
  String _selectedFilter = 'all'; // all, disease, healthy, tomato

  AuthService? _authService;
  ScanSyncService? _syncService;
  String? _lastScopeKey;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final auth = context.read<AuthService>();
    if (!identical(auth, _authService)) {
      _authService?.removeListener(_handleAuthChanged);
      _authService = auth;
      auth.addListener(_handleAuthChanged);
      _syncService = _resolveSyncService(context, auth);
      _lastScopeKey = ScanHistoryScopeSnapshot.capture(auth).key;
      _loadScans();
      _startBackgroundSync();
    }
  }

  @override
  void dispose() {
    _authService?.removeListener(_handleAuthChanged);
    _searchController.dispose();
    super.dispose();
  }

  ScanSyncService _resolveSyncService(BuildContext context, AuthService auth) {
    try {
      return context.read<ScanSyncService>();
    } on ProviderNotFoundException {
      return ScanSyncService.forAuth(auth);
    }
  }

  void _handleAuthChanged() {
    if (!mounted) return;
    final auth = _authService;
    if (auth == null) return;
    final scopeKey = ScanHistoryScopeSnapshot.capture(auth).key;
    if (scopeKey == _lastScopeKey) return;
    _lastScopeKey = scopeKey;
    _reloadScans();
    _startBackgroundSync();
  }

  void _loadScans() {
    final sync = _syncService;
    if (sync == null) {
      _scansFuture = Future<ScopedScansLoad>.value(const ScopedScansLoad());
      return;
    }
    _scansFuture = sync.loadScopedHistory();
  }

  void _reloadScans() {
    if (!mounted) return;
    setState(_loadScans);
  }

  void _startBackgroundSync() {
    final sync = _syncService;
    final auth = _authService;
    if (sync == null ||
        auth == null ||
        !auth.isLoggedIn ||
        auth.isGuest ||
        auth.currentUserId == null) {
      return;
    }
    final epoch = auth.sessionEpoch;
    final userId = auth.currentUserId!;
    unawaited(_runBackgroundSync(sync, epoch, userId));
  }

  Future<void> _runBackgroundSync(
    ScanSyncService sync,
    int epoch,
    int userId,
  ) async {
    try {
      final result = await sync.syncCurrentUser();
      if (!mounted) return;
      final auth = _authService;
      if (auth == null ||
          !auth.isUserSessionCurrent(epoch: epoch, userId: userId) ||
          result.sessionChanged) {
        return;
      }
      _reloadScans();
    } catch (_) {
      // Local history remains available when background sync fails.
    }
  }

  Future<void> _awaitCurrentLoad() async {
    try {
      await _scansFuture;
    } catch (_) {
      // The FutureBuilder renders the local state for storage errors.
    }
  }

  Future<void> _refreshScans() async {
    final sync = _syncService;
    final auth = _authService;
    if (sync == null || auth == null) {
      _reloadScans();
      await _awaitCurrentLoad();
      return;
    }

    if (auth.isLoggedIn && !auth.isGuest && auth.currentUserId != null) {
      final epoch = auth.sessionEpoch;
      final userId = auth.currentUserId!;
      ScanSyncResult? result;
      try {
        result = await sync.syncCurrentUser();
      } catch (_) {
        result = null;
      }
      if (!mounted) return;

      final currentAuth = _authService;
      if (currentAuth != null &&
          currentAuth.isUserSessionCurrent(epoch: epoch, userId: userId)) {
        _reloadScans();
        await _awaitCurrentLoad();
        if (!mounted) return;
        final authAfterLoad = _authService;
        if (authAfterLoad == null ||
            !authAfterLoad.isUserSessionCurrent(epoch: epoch, userId: userId)) {
          return;
        }
        final syncResult = result;
        if (syncResult != null) {
          final isAr = context.read<LanguageService>().language.isArabic;
          if (syncResult.unresolvedUploads > 0) {
            _showSnackBar(
              isAr
                  ? 'بعض الفحوصات محفوظة محليًا ولم يتم تأكيد حفظها على الخادم بعد.'
                  : 'Some scans are saved locally but could not be confirmed with the server yet.',
              isError: true,
            );
          } else if (!syncResult.sessionChanged &&
              syncResult.errorCode != null) {
            final message = syncResult.localizedError(isAr);
            if (message != null) {
              _showSnackBar(message, isError: true);
            }
          }
        }
        return;
      }
    }

    _reloadScans();
    await _awaitCurrentLoad();
  }

  void _showSnackBar(String message, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          behavior: SnackBarBehavior.floating,
          backgroundColor: isError ? AppColors.diseaseText : null,
        ),
      );
  }

  Future<void> _deleteScan(ScanRecord scan, bool isAr) async {
    final id = scan.id;
    if (id == null) return;
    final sync = _syncService;
    final auth = _authService;
    if (sync == null || auth == null) return;
    final scope = ScanHistoryScopeSnapshot.capture(auth);

    ScanDeleteResult result;
    try {
      result = await sync.deleteScan(scan);
    } catch (error) {
      if (!mounted) return;
      if (!scope.isCurrent(auth)) {
        _reloadScans();
        return;
      }
      _showSnackBar(
        '${isAr ? 'حدث خطأ أثناء الحذف' : 'Failed to delete'}: $error',
        isError: true,
      );
      return;
    }
    if (!mounted) return;

    if (result.sessionChanged || !scope.isCurrent(auth)) {
      _reloadScans();
      return;
    }
    if (!result.deleted) {
      final message =
          result.localizedError(isAr) ??
          (isAr ? 'تعذر حذف الفحص' : 'Failed to delete scan');
      _showSnackBar(message, isError: true);
      return;
    }

    _showSnackBar(isAr ? 'تم حذف الفحص من السجل' : 'Scan removed from history');
    _reloadScans();
  }

  Future<void> _viewScan(ScanRecord scan) async {
    final imageBytes = scan.imageBytes;

    final predictions = <Prediction>[
      Prediction(label: scan.diseaseName, confidence: scan.confidence),
    ];

    if (!mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<ResultScreen>(
        builder: (_) => ResultScreen(
          imageBytes: imageBytes ?? Uint8List(0),
          imagePath: scan.imagePath,
          predictions: predictions,
          timestamp: scan.timestamp,
        ),
      ),
    );
  }

  List<ScanRecord> _applyFilters(List<ScanRecord> scans) {
    return scans.where((scan) {
      final isHealthy = scan.diseaseName.toLowerCase().contains('healthy');

      if (_selectedFilter == 'disease' && isHealthy) return false;
      if (_selectedFilter == 'healthy' && !isHealthy) return false;
      if (_selectedFilter == 'tomato' &&
          !scan.cropName.toLowerCase().contains('tomato')) {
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
        child: FutureBuilder<ScopedScansLoad>(
          future: _scansFuture,
          builder: (context, snapshot) {
            final allScans = snapshot.data?.scans ?? const <ScanRecord>[];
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
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 5,
                            ),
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
                        isAr
                            ? 'محفوظة محلياً على هذا الجهاز'
                            : 'Saved locally on this device',
                        style: const TextStyle(
                          fontSize: 13.5,
                          color: AppColors.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 14),
                      // Search Field
                      TextField(
                        controller: _searchController,
                        onChanged: (val) =>
                            setState(() => _searchQuery = val.trim()),
                        decoration: InputDecoration(
                          hintText: isAr
                              ? 'ابحث باسم المحصول أو المرض...'
                              : 'Filter by crop or condition...',
                          prefixIcon: const Icon(
                            Icons.search_rounded,
                            color: AppColors.textSecondary,
                          ),
                          suffixIcon: _searchQuery.isNotEmpty
                              ? IconButton(
                                  icon: const Icon(
                                    Icons.close_rounded,
                                    size: 18,
                                  ),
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
                              onTap: () =>
                                  setState(() => _selectedFilter = 'all'),
                            ),
                            const SizedBox(width: 8),
                            _FilterPill(
                              label: isAr ? 'مصاب' : 'Disease',
                              selected: _selectedFilter == 'disease',
                              onTap: () =>
                                  setState(() => _selectedFilter = 'disease'),
                            ),
                            const SizedBox(width: 8),
                            _FilterPill(
                              label: isAr ? 'سليم' : 'Healthy',
                              selected: _selectedFilter == 'healthy',
                              onTap: () =>
                                  setState(() => _selectedFilter = 'healthy'),
                            ),
                            const SizedBox(width: 8),
                            _FilterPill(
                              label: isAr ? 'طماطم' : 'Tomato',
                              selected: _selectedFilter == 'tomato',
                              onTap: () =>
                                  setState(() => _selectedFilter = 'tomato'),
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
                            isAr
                                ? 'لا توجد نتائج مطابقة للبحث'
                                : 'No matching scans found',
                            style: const TextStyle(
                              color: AppColors.textSecondary,
                            ),
                          ),
                        )
                      : RefreshIndicator(
                          onRefresh: _refreshScans,
                          child: ListView.separated(
                            padding: const EdgeInsets.fromLTRB(20, 4, 20, 28),
                            itemCount: filteredScans.length,
                            separatorBuilder: (_, _) =>
                                const SizedBox(height: 12),
                            itemBuilder: (context, index) {
                              final scan = filteredScans[index];
                              return _HistoryCardTile(
                                scan: scan,
                                language: language,
                                isAr: isAr,
                                onDelete: () => _deleteScan(scan, isAr),
                                onView: () => _viewScan(scan),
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
    required this.onView,
  });

  final ScanRecord scan;
  final AppLanguage language;
  final bool isAr;
  final VoidCallback onDelete;
  final VoidCallback onView;

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<DiseaseInfo>(
      future: scan.diseaseId == null
          ? DiseaseInfoService().findByPredictionLabel(
              scan.diseaseName,
              language: language,
            )
          : DiseaseInfoService().findById(scan.diseaseId!, language: language),
      builder: (context, snapshot) {
        final disease =
            snapshot.data ??
            DiseaseInfo.fallback(scan.diseaseName, language: language);
        final isHealthy =
            scan.diseaseName.toLowerCase().contains('healthy') ||
            disease.severity.toLowerCase() == 'none';

        return InkWell(
          onTap: onView,
          borderRadius: BorderRadius.circular(18),
          child: Container(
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
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: isHealthy
                              ? AppColors.healthyBg
                              : AppColors.diseaseBg,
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
                              color: isHealthy
                                  ? AppColors.primaryDark
                                  : AppColors.diseaseText,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              isHealthy
                                  ? (isAr ? 'ورقة سليمة' : 'Healthy Leaf')
                                  : (isAr ? 'اشتباه مرض' : 'Disease Detected'),
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color: isHealthy
                                    ? AppColors.primaryDark
                                    : AppColors.diseaseText,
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
                  icon: const Icon(
                    Icons.delete_outline_rounded,
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  String _formatDateTime(DateTime dt) {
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
                child: const Icon(
                  Icons.history_rounded,
                  color: AppColors.primaryDark,
                  size: 26,
                ),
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
