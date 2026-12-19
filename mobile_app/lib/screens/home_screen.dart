import 'dart:io';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/scan_record.dart';
import '../services/auth_service.dart';
import '../services/connection_status_service.dart';
import '../services/language_service.dart';
import '../services/scan_sync_service.dart';
import '../utils/theme.dart';
import 'browse_diseases_screen.dart';
import 'camera_screen.dart';
import 'history_screen.dart';
import 'login_screen.dart';
import 'settings_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _currentIndex = 0;
  bool _openingScanner = false;
  AuthService? _authService;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final auth = context.read<AuthService>();
    if (!identical(auth, _authService)) {
      _authService?.removeListener(_handleAuthChanged);
      _authService = auth;
      auth.addListener(_handleAuthChanged);
    }
  }

  void _handleAuthChanged() {
    final auth = _authService;
    if (!mounted || auth == null) return;
    if (auth.sessionNotice == null || auth.canAccessApp) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final current = _authService;
      if (current == null ||
          current.sessionNotice == null ||
          current.canAccessApp) {
        return;
      }
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute<void>(builder: (_) => const LoginScreen()),
        (_) => false,
      );
    });
  }

  @override
  void dispose() {
    _authService?.removeListener(_handleAuthChanged);
    super.dispose();
  }

  void _selectTab(int index) {
    if (index == _currentIndex) return;
    setState(() => _currentIndex = index);
  }

  Future<void> _openScanner({bool openGalleryOnStart = false}) async {
    if (_openingScanner) return;
    setState(() => _openingScanner = true);
    try {
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => CameraScreen(openGalleryOnStart: openGalleryOnStart),
        ),
      );
      if (mounted) setState(() {}); // Refresh recent scans after returning
    } finally {
      if (mounted) setState(() => _openingScanner = false);
    }
  }

  void _openLibrary() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => const BrowseDiseasesScreen()),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isAr = context.watch<LanguageService>().language.isArabic;

    final screens = <Widget>[
      _DashboardTab(
        onScanLeaf: () => _openScanner(openGalleryOnStart: false),
        onPickGallery: () => _openScanner(openGalleryOnStart: true),
        onExploreCrops: _openLibrary,
        onViewHistory: () => _selectTab(1),
      ),
      const HistoryScreen(),
      const BrowseDiseasesScreen(),
      SettingsScreen(onOpenLibrary: _openLibrary),
    ];

    return PopScope(
      canPop: _currentIndex == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _selectTab(0);
      },
      child: Scaffold(
        backgroundColor: AppColors.backgroundCream,
        body: screens[_currentIndex],
        bottomNavigationBar: Container(
          decoration: const BoxDecoration(
            color: AppColors.cardSurface,
            border: Border(top: BorderSide(color: AppColors.cardBorder, width: 1)),
          ),
          child: NavigationBar(
            selectedIndex: _currentIndex,
            onDestinationSelected: _selectTab,
            height: 68,
            destinations: [
              NavigationDestination(
                icon: const Icon(Icons.home_outlined),
                selectedIcon: const Icon(Icons.home_rounded, color: AppColors.primaryDark),
                label: isAr ? 'الرئيسية' : 'Home',
              ),
              NavigationDestination(
                icon: const Icon(Icons.history_rounded),
                selectedIcon: const Icon(Icons.history_rounded, color: AppColors.primaryDark),
                label: isAr ? 'السجل' : 'History',
              ),
              NavigationDestination(
                icon: const Icon(Icons.eco_outlined),
                selectedIcon: const Icon(Icons.eco_rounded, color: AppColors.primaryDark),
                label: isAr ? 'المحاصيل' : 'Crops',
              ),
              NavigationDestination(
                icon: const Icon(Icons.person_outline_rounded),
                selectedIcon: const Icon(Icons.person_rounded, color: AppColors.primaryDark),
                label: isAr ? 'الإعدادات' : 'Settings',
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DashboardTab extends StatelessWidget {
  const _DashboardTab({
    required this.onScanLeaf,
    required this.onPickGallery,
    required this.onExploreCrops,
    required this.onViewHistory,
  });

  final VoidCallback onScanLeaf;
  final VoidCallback onPickGallery;
  final VoidCallback onExploreCrops;
  final VoidCallback onViewHistory;

  @override
  Widget build(BuildContext context) {
    final isAr = context.watch<LanguageService>().language.isArabic;

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 28),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _TopAppBarHeader(isAr: isAr),
            const SizedBox(height: 18),
            _HeroActionCard(
              isAr: isAr,
              onScanLeaf: onScanLeaf,
              onPickGallery: onPickGallery,
            ),
            const SizedBox(height: 24),
            _SectionHeader(
              title: isAr ? 'المحاصيل المدعومة' : 'Supported Crops',
              actionLabel: isAr ? 'استكشاف الكل' : 'Explore all',
              onAction: onExploreCrops,
            ),
            const SizedBox(height: 12),
            _SupportedCropsGrid(isAr: isAr, onTapCrop: onExploreCrops),
            const SizedBox(height: 24),
            _SectionHeader(
              title: isAr ? 'أحدث الفحوصات' : 'Recent Scans',
              actionLabel: isAr ? 'السجل' : 'View history',
              onAction: onViewHistory,
            ),
            const SizedBox(height: 12),
            _RecentScansList(isAr: isAr, onTapViewAll: onViewHistory),
          ],
        ),
      ),
    );
  }
}

class _TopAppBarHeader extends StatelessWidget {
  const _TopAppBarHeader({required this.isAr});
  final bool isAr;

  @override
  Widget build(BuildContext context) {
    final status = context.watch<ConnectionStatusService?>()?.status ??
        ConnectionStatus.checking;
    final (label, icon, color) = switch (status) {
      ConnectionStatus.online => (
        isAr ? 'متصل' : 'Online', Icons.wifi, AppColors.primaryEmerald,
      ),
      ConnectionStatus.offline => (
        isAr ? 'وضع عدم الاتصال' : 'Offline Mode',
        Icons.wifi_off, Colors.orange,
      ),
      ConnectionStatus.serverUnavailable => (
        isAr ? 'الخادم غير متاح' : 'Server Unavailable',
        Icons.cloud_off, AppColors.diseaseText,
      ),
      ConnectionStatus.checking => (
        isAr ? 'جارٍ التحقق' : 'Checking…',
        Icons.sync, AppColors.textSecondary,
      ),
    };

    return Row(
      children: [
        Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            color: AppColors.primaryDark,
            borderRadius: BorderRadius.circular(12),
          ),
          child: const Icon(Icons.eco_outlined, color: Colors.white, size: 24),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                isAr ? 'صحة النبات' : 'Plant Health',
                style: const TextStyle(
                  fontSize: 19,
                  fontWeight: FontWeight.w800,
                  color: AppColors.textPrimary,
                  height: 1.15,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                isAr ? 'فحص الأوراق بالذكاء الاصطناعي' : 'On-device leaf check',
                style: const TextStyle(
                  fontSize: 12.5,
                  color: AppColors.textSecondary,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: AppColors.cardSurface,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: AppColors.cardBorder),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 15, color: color),
              const SizedBox(width: 5),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 96),
                child: Text(
                  label,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: color,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _HeroActionCard extends StatelessWidget {
  const _HeroActionCard({
    required this.isAr,
    required this.onScanLeaf,
    required this.onPickGallery,
  });

  final bool isAr;
  final VoidCallback onScanLeaf;
  final VoidCallback onPickGallery;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        color: AppColors.primaryDark,
        borderRadius: BorderRadius.circular(24),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            isAr
                ? 'افحص أوراق\nمحصولك خلال ثوانٍ'
                : 'Check your crop\nleaf in seconds',
            style: const TextStyle(
              fontSize: 26,
              fontWeight: FontWeight.w800,
              color: Colors.white,
              height: 1.2,
              letterSpacing: -0.4,
            ),
          ),
          const SizedBox(height: 10),
          Text(
            isAr
                ? 'التقط صورة واضحة للورقة أو اخترها من المعرض للحصول على فحص أولي فوري دون الحاجة للاتصال بالإنترنت.'
                : 'Capture or choose a clear leaf photo for an instant, offline preliminary health check.',
            style: TextStyle(
              fontSize: 13.5,
              color: Colors.white.withValues(alpha: 0.85),
              height: 1.45,
            ),
          ),
          const SizedBox(height: 20),
          SizedBox(
            width: double.infinity,
            height: 50,
            child: ElevatedButton.icon(
              onPressed: onScanLeaf,
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.white,
                foregroundColor: AppColors.primaryDark,
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              icon: const Icon(Icons.camera_alt_outlined, size: 20),
              label: Text(
                isAr ? 'فحص ورقة النبات' : 'Scan Plant Leaf',
                style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
              ),
            ),
          ),
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            height: 50,
            child: ElevatedButton.icon(
              onPressed: onPickGallery,
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primaryEmerald,
                foregroundColor: Colors.white,
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              icon: const Icon(Icons.photo_library_outlined, size: 20),
              label: Text(
                isAr ? 'اختيار من المعرض' : 'Choose from Gallery',
                style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({
    required this.title,
    required this.actionLabel,
    required this.onAction,
  });

  final String title;
  final String actionLabel;
  final VoidCallback onAction;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Expanded(
          child: Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 17.5,
              fontWeight: FontWeight.w800,
              color: AppColors.textPrimary,
            ),
          ),
        ),
        const SizedBox(width: 12),
        Flexible(
          child: GestureDetector(
            onTap: onAction,
            child: Text(
              actionLabel,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w700,
                color: AppColors.primaryEmerald,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _SupportedCropsGrid extends StatelessWidget {
  const _SupportedCropsGrid({required this.isAr, required this.onTapCrop});
  final bool isAr;
  final VoidCallback onTapCrop;

  @override
  Widget build(BuildContext context) {
    final crops = [
      (
        name: isAr ? 'الطماطم' : 'Tomato',
        sub: isAr ? '١٠ حالات مدعومة' : '10 classes',
        icon: Icons.local_florist_outlined,
        tint: const Color(0xFFD94F4F),
      ),
      (
        name: isAr ? 'البطاطس' : 'Potato',
        sub: isAr ? '٣ حالات مدعومة' : '3 classes',
        icon: Icons.spa_outlined,
        tint: const Color(0xFFB5833E),
      ),
      (
        name: isAr ? 'الفلفل الحلو' : 'Bell Pepper',
        sub: isAr ? 'حالتان مدعومتان' : '2 classes',
        icon: Icons.eco_outlined,
        tint: const Color(0xFF1D6B4F),
      ),
      (
        name: isAr ? 'العنب' : 'Grape',
        sub: isAr ? '٤ حالات مدعومة' : '4 classes',
        icon: Icons.grass_outlined,
        tint: const Color(0xFF6B4E9B),
      ),
      (
        name: isAr ? 'التفاح' : 'Apple',
        sub: isAr ? '٤ حالات مدعومة' : '4 classes',
        icon: Icons.apple_outlined,
        tint: const Color(0xFF8E44AD),
      ),
      (
        name: isAr ? 'التوت الأزرق' : 'Blueberry',
        sub: isAr ? 'حالة واحدة مدعومة' : '1 class',
        icon: Icons.local_florist_outlined,
        tint: const Color(0xFF4A235A),
      ),
      (
        name: isAr ? 'الكرز' : 'Cherry',
        sub: isAr ? 'حالتان مدعومتان' : '2 classes',
        icon: Icons.local_florist_outlined,
        tint: const Color(0xFFC62828),
      ),
      (
        name: isAr ? 'الذرة' : 'Corn',
        sub: isAr ? '٤ حالات مدعومة' : '4 classes',
        icon: Icons.grain_outlined,
        tint: const Color(0xFFF9A825),
      ),
      (
        name: isAr ? 'البرتقال' : 'Orange',
        sub: isAr ? 'حالة واحدة مدعومة' : '1 class',
        icon: Icons.local_florist_outlined,
        tint: const Color(0xFFF57C00),
      ),
      (
        name: isAr ? 'الخوخ' : 'Peach',
        sub: isAr ? 'حالتان مدعومتان' : '2 classes',
        icon: Icons.local_florist_outlined,
        tint: const Color(0xFFFB8C00),
      ),
      (
        name: isAr ? 'التوت الأحمر' : 'Raspberry',
        sub: isAr ? 'حالة واحدة مدعومة' : '1 class',
        icon: Icons.local_florist_outlined,
        tint: const Color(0xFFAD1457),
      ),
      (
        name: isAr ? 'فول الصويا' : 'Soybean',
        sub: isAr ? 'حالة واحدة مدعومة' : '1 class',
        icon: Icons.grain_outlined,
        tint: const Color(0xFF33691E),
      ),
      (
        name: isAr ? 'اليقطين' : 'Squash',
        sub: isAr ? 'حالة واحدة مدعومة' : '1 class',
        icon: Icons.local_florist_outlined,
        tint: const Color(0xFFF57F17),
      ),
      (
        name: isAr ? 'الفراولة' : 'Strawberry',
        sub: isAr ? 'حالتان مدعومتان' : '2 classes',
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
          onTap: onTapCrop,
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
                          fontSize: 15.5,
                          fontWeight: FontWeight.w700,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        crop.sub,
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
              ],
            ),
          ),
        );
      },
    );
  }
}

class _RecentScansList extends StatelessWidget {
  const _RecentScansList({required this.isAr, required this.onTapViewAll});
  final bool isAr;
  final VoidCallback onTapViewAll;

  ScanSyncService _resolveSyncService(BuildContext context, AuthService auth) {
    try {
      return context.read<ScanSyncService>();
    } on ProviderNotFoundException {
      return ScanSyncService.forAuth(auth);
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthService>();
    final sync = _resolveSyncService(context, auth);
    final scope = ScanHistoryScopeSnapshot.capture(auth);
    return FutureBuilder<ScopedScansLoad>(
      key: ValueKey(scope.key),
      future: sync.loadScopedHistory(),
      builder: (context, snapshot) {
        final scans = (snapshot.data?.scans ?? const <ScanRecord>[])
            .take(2)
            .toList();

        if (scans.isEmpty) {
          return Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: AppColors.cardSurface,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: AppColors.cardBorder),
            ),
            child: Column(
              children: [
                const Icon(Icons.history_rounded, color: AppColors.primaryEmerald, size: 28),
                const SizedBox(height: 8),
                Text(
                  isAr ? 'لا توجد فحوصات محفوظة بعد' : 'No Saved Scans Yet',
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  isAr
                      ? 'ستظهر هنا نتائج الفحوصات التي تقوم بها على هاتفك.'
                      : 'Completed leaf checks are saved locally on your phone.',
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 12.5, color: AppColors.textSecondary),
                ),
              ],
            ),
          );
        }

        return Column(
          children: scans.map((scan) {
            final isHealthy = scan.diseaseName.toLowerCase().contains('healthy');
            final cleanDisease = scan.diseaseName.contains('___')
                ? scan.diseaseName.split('___').last.replaceAll('_', ' ')
                : scan.diseaseName.replaceAll('_', ' ');

            return Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: InkWell(
                onTap: onTapViewAll,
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
                        borderRadius: BorderRadius.circular(12),
                        child: _buildThumbnail(scan),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${scan.cropName} · $cleanDisease',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 14.5,
                                fontWeight: FontWeight.w700,
                                color: AppColors.textPrimary,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Row(
                              children: [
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
                                        color: isHealthy
                                            ? AppColors.primaryDark
                                            : AppColors.diseaseText,
                                      ),
                                      const SizedBox(width: 4),
                                      Text(
                                        isHealthy
                                            ? (isAr ? 'سليم' : 'Healthy')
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
                                const SizedBox(width: 8),
                                Flexible(
                                  child: Text(
                                    _formatTime(scan.timestamp, isAr),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 11.5,
                                      color: AppColors.textSecondary,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const Icon(Icons.chevron_right_rounded, color: AppColors.textSecondary),
                    ],
                  ),
                ),
              ),
            );
          }).toList(),
        );
      },
    );
  }

  Widget _buildThumbnail(ScanRecord scan) {
    final bytes = scan.imageBytes;
    if (bytes != null) {
      return Image.memory(bytes, width: 56, height: 56, fit: BoxFit.cover);
    }
    if (scan.imagePath.isNotEmpty && File(scan.imagePath).existsSync()) {
      return Image.file(File(scan.imagePath), width: 56, height: 56, fit: BoxFit.cover);
    }
    return Container(
      width: 56,
      height: 56,
      color: AppColors.healthyBg,
      child: const Icon(Icons.eco_outlined, color: AppColors.primaryDark),
    );
  }

  String _formatTime(DateTime dt, bool isAr) {
    final now = DateTime.now();
    final isToday = dt.year == now.year && dt.month == now.month && dt.day == now.day;
    final hh = dt.hour.toString().padLeft(2, '0');
    final mm = dt.minute.toString().padLeft(2, '0');
    if (isToday) {
      return isAr ? 'اليوم، $hh:$mm' : 'Today, $hh:$mm';
    }
    return '${dt.day}/${dt.month}/${dt.year}';
  }
}