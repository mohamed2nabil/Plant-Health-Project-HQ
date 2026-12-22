import 'package:flutter/material.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:provider/provider.dart';

import '../models/scan_record.dart';
import '../models/disease_info.dart';
import '../services/app_localizations.dart';
import '../services/auth_service.dart';
import '../services/disease_info_service.dart';
import '../services/language_service.dart';
import '../services/scan_sync_service.dart';

class StatisticsScreen extends StatefulWidget {
  const StatisticsScreen({super.key});

  @override
  State<StatisticsScreen> createState() => _StatisticsScreenState();
}

class _StatisticsScreenState extends State<StatisticsScreen> {
  Future<ScopedScansLoad> _scansFuture = Future<ScopedScansLoad>.value(
    const ScopedScansLoad(),
  );
  String? _diseaseCacheKey;
  Future<Map<String, DiseaseInfo>>? _diseaseInfoFuture;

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
    }
  }

  @override
  void dispose() {
    _authService?.removeListener(_handleAuthChanged);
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
  }

  void _loadScans() {
    final sync = _syncService;
    _scansFuture = sync == null
        ? Future<ScopedScansLoad>.value(const ScopedScansLoad())
        : sync.loadScopedHistory();
    _diseaseCacheKey = null;
    _diseaseInfoFuture = null;
  }

  void _reloadScans() {
    if (!mounted) return;
    setState(_loadScans);
  }

  Future<void> _awaitCurrentLoad() async {
    try {
      await _scansFuture;
    } catch (_) {
      // The FutureBuilder renders the stored error state.
    }
  }

  Future<Map<String, DiseaseInfo>> _diseasesFor(
    List<ScanRecord> scans,
    AppLanguage language,
  ) {
    final keys =
        scans.map((scan) => scan.diseaseId ?? scan.diseaseName).toSet().toList()
          ..sort();
    final cacheKey = '${language.code}:${keys.join('|')}';
    if (_diseaseCacheKey != cacheKey || _diseaseInfoFuture == null) {
      _diseaseCacheKey = cacheKey;
      _diseaseInfoFuture =
          Future.wait([
            for (final scan in scans)
              if (scan.diseaseId != null)
                DiseaseInfoService().findById(
                  scan.diseaseId!,
                  language: language,
                )
              else
                DiseaseInfoService().findByPredictionLabel(
                  scan.diseaseName,
                  language: language,
                ),
          ]).then((diseases) {
            return {
              for (var index = 0; index < scans.length; index++)
                scans[index].diseaseId ?? scans[index].diseaseName:
                    diseases[index],
            };
          });
    }
    return _diseaseInfoFuture!;
  }

  Future<void> _refreshScans() async {
    final sync = _syncService;
    final auth = _authService;
    if (sync != null &&
        auth != null &&
        auth.isLoggedIn &&
        !auth.isGuest &&
        auth.currentUserId != null) {
      final epoch = auth.sessionEpoch;
      final userId = auth.currentUserId!;
      try {
        await sync.syncCurrentUser();
      } catch (_) {
        // Keep showing local statistics when refresh fails.
      }
      if (!mounted) return;
      final currentAuth = _authService;
      if (currentAuth == null ||
          !currentAuth.isUserSessionCurrent(epoch: epoch, userId: userId)) {
        _reloadScans();
        await _awaitCurrentLoad();
        return;
      }
    }
    _reloadScans();
    await _awaitCurrentLoad();
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context);
    final language = context.watch<LanguageService>().language;
    return Scaffold(
      appBar: AppBar(
        title: Text(strings.text('statistics')),
        centerTitle: true,
      ),
      body: FutureBuilder<ScopedScansLoad>(
        future: _scansFuture,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }

          if (snapshot.hasError) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  strings.text(
                    'statistics_failed',
                    values: {'error': '${snapshot.error}'},
                  ),
                  textAlign: TextAlign.center,
                ),
              ),
            );
          }

          final scans = snapshot.data?.scans ?? const <ScanRecord>[];
          if (scans.isEmpty) {
            return Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  strings.text('no_statistics'),
                  textAlign: TextAlign.center,
                ),
              ),
            );
          }

          return FutureBuilder<Map<String, DiseaseInfo>>(
            future: _diseasesFor(scans, language),
            builder: (context, diseaseSnapshot) {
              final diseases =
                  diseaseSnapshot.data ?? const <String, DiseaseInfo>{};
              return RefreshIndicator(
                onRefresh: _refreshScans,
                child: ListView(
                  // Clear the floating taskbar drawn by Scaffold.extendBody.
                  padding: EdgeInsets.fromLTRB(
                    16,
                    16,
                    16,
                    16 + MediaQuery.paddingOf(context).bottom,
                  ),
                  children: [
                    _TotalScansCard(totalScans: scans.length),
                    const SizedBox(height: 16),
                    _HealthBalanceCard(scans: scans),
                    const SizedBox(height: 16),
                    _CropDistributionCard(scans: scans, diseases: diseases),
                  ],
                ),
              );
            },
          );
        },
      ),
    );
  }
}

class _TotalScansCard extends StatelessWidget {
  const _TotalScansCard({required this.totalScans});

  final int totalScans;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            const Icon(Icons.analytics_outlined, size: 36),
            const SizedBox(width: 12),
            Text(
              AppLocalizations.of(
                context,
              ).text('total_scans', values: {'count': '$totalScans'}),
              style: Theme.of(context).textTheme.titleLarge,
            ),
          ],
        ),
      ),
    );
  }
}

class _HealthBalanceCard extends StatelessWidget {
  const _HealthBalanceCard({required this.scans});

  final List<ScanRecord> scans;

  @override
  Widget build(BuildContext context) {
    final healthy = scans
        .where((scan) => scan.diseaseName.toLowerCase().contains('healthy'))
        .length;
    final diseased = scans.length - healthy;
    final healthyPercent = healthy / scans.length * 100;
    final diseasedPercent = diseased / scans.length * 100;
    final colorScheme = Theme.of(context).colorScheme;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              AppLocalizations.of(context).text('healthy_vs_disease'),
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 16),
            SizedBox(
              height: 220,
              child: PieChart(
                PieChartData(
                  sectionsSpace: 2,
                  centerSpaceRadius: 40,
                  sections: [
                    PieChartSectionData(
                      value: healthy.toDouble(),
                      title: '${healthyPercent.toStringAsFixed(0)}%',
                      color: colorScheme.primary,
                      radius: 72,
                      titleStyle: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    PieChartSectionData(
                      value: diseased.toDouble(),
                      title: '${diseasedPercent.toStringAsFixed(0)}%',
                      color: const Color(0xFFC0392B),
                      radius: 72,
                      titleStyle: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            _LegendRow(
              color: colorScheme.primary,
              label: AppLocalizations.of(context).text('healthy'),
              value: '${healthyPercent.toStringAsFixed(1)}%',
            ),
            _LegendRow(
              color: const Color(0xFFC0392B),
              label: AppLocalizations.of(context).text('disease'),
              value: '${diseasedPercent.toStringAsFixed(1)}%',
            ),
          ],
        ),
      ),
    );
  }
}

class _CropDistributionCard extends StatelessWidget {
  const _CropDistributionCard({required this.scans, required this.diseases});

  final List<ScanRecord> scans;
  final Map<String, DiseaseInfo> diseases;

  @override
  Widget build(BuildContext context) {
    final counts = _cropCounts(scans, diseases);
    final maxValue = counts.values.reduce((a, b) => a > b ? a : b).toDouble();
    final colorScheme = Theme.of(context).colorScheme;
    final entries = counts.entries.toList();

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              AppLocalizations.of(context).text('crop_scan_counts'),
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 16),
            SizedBox(
              height: 220,
              child: BarChart(
                BarChartData(
                  maxY: maxValue,
                  barGroups: [
                    for (var index = 0; index < entries.length; index++)
                      BarChartGroupData(
                        x: index,
                        barRods: [
                          BarChartRodData(
                            toY: entries[index].value.toDouble(),
                            color: colorScheme.primary,
                            width: 24,
                            borderRadius: BorderRadius.circular(6),
                          ),
                        ],
                      ),
                  ],
                  gridData: const FlGridData(show: true),
                  borderData: FlBorderData(show: false),
                  titlesData: FlTitlesData(
                    topTitles: const AxisTitles(
                      sideTitles: SideTitles(showTitles: false),
                    ),
                    rightTitles: const AxisTitles(
                      sideTitles: SideTitles(showTitles: false),
                    ),
                    bottomTitles: AxisTitles(
                      sideTitles: SideTitles(
                        showTitles: true,
                        reservedSize: 42,
                        getTitlesWidget: (value, meta) {
                          final index = value.toInt();
                          if (index < 0 || index >= entries.length) {
                            return const SizedBox.shrink();
                          }
                          return Padding(
                            padding: const EdgeInsets.only(top: 8),
                            child: Text(
                              entries[index].key,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),
            for (final entry in entries)
              _LegendRow(
                color: colorScheme.primary,
                label: entry.key,
                value: entry.value.toString(),
              ),
          ],
        ),
      ),
    );
  }

  Map<String, int> _cropCounts(
    List<ScanRecord> scans,
    Map<String, DiseaseInfo> diseases,
  ) {
    final counts = <String, int>{};
    for (final scan in scans) {
      final key = scan.diseaseId ?? scan.diseaseName;
      final crop = diseases[key]?.crop ?? scan.cropName;
      counts.update(crop, (value) => value + 1, ifAbsent: () => 1);
    }

    final sortedEntries = counts.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    return Map.fromEntries(sortedEntries.take(6));
  }
}

class _LegendRow extends StatelessWidget {
  const _LegendRow({
    required this.color,
    required this.label,
    required this.value,
  });

  final Color color;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          Container(
            width: 12,
            height: 12,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
          ),
          const SizedBox(width: 8),
          Text(value),
        ],
      ),
    );
  }
}
