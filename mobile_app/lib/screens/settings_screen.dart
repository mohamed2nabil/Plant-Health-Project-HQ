import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../services/auth_service.dart';
import '../services/language_service.dart';
import '../utils/theme.dart';
import 'browse_diseases_screen.dart';
import 'login_screen.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key, this.onOpenLibrary});

  final VoidCallback? onOpenLibrary;

  Future<void> _handleLogout(BuildContext context, bool isAr) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(isAr ? 'تسجيل الخروج' : 'Sign Out'),
        content: Text(
          isAr
              ? 'هل أنت متأكد أنك تريد تسجيل الخروج من حسابك؟'
              : 'Are you sure you want to sign out of your account?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(isAr ? 'إلغاء' : 'Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.diseaseText,
            ),
            child: Text(isAr ? 'خروج' : 'Sign Out'),
          ),
        ],
      ),
    );

    if (confirmed != true || !context.mounted) return;

    await context.read<AuthService>().logout();
    if (!context.mounted) return;

    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute<void>(builder: (_) => const LoginScreen()),
      (_) => false,
    );
  }

  @override
  Widget build(BuildContext context) {
    final languageService = context.watch<LanguageService>();
    final authService = context.watch<AuthService>();
    final currentLang = languageService.language;
    final isAr = currentLang.isArabic;
    final user = authService.currentUser;

    return Scaffold(
      backgroundColor: AppColors.backgroundCream,
      body: SafeArea(
        bottom: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 28),
          children: [
            Text(
              isAr ? 'الملف الشخصي والإعدادات' : 'Profile & Settings',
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
                  ? 'إدارة حسابك وتفضيلات التطبيق. تبقى جميع الفحوصات محفوظة على هاتفك.'
                  : 'Manage your account and app preferences. All scans stay on your phone.',
              style: const TextStyle(
                fontSize: 13.5,
                color: AppColors.textSecondary,
              ),
            ),
            const SizedBox(height: 20),

            // Account Profile Card
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: AppColors.cardSurface,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: AppColors.cardBorder),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 48,
                        height: 48,
                        decoration: BoxDecoration(
                          color: AppColors.healthyBg,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Icon(
                          user != null ? Icons.person_rounded : Icons.person_outline_rounded,
                          color: AppColors.primaryDark,
                          size: 26,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              user != null
                                  ? user.name
                                  : (isAr ? 'وضع الزائر' : 'Guest Mode'),
                              style: const TextStyle(
                                fontSize: 16.5,
                                fontWeight: FontWeight.w800,
                                color: AppColors.textPrimary,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              user != null
                                  ? '${user.email} · ${user.farmType}'
                                  : (isAr
                                      ? 'سجّل الدخول لحفظ بيانات ملفك الشخصي'
                                      : 'Sign in to personalize your profile'),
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
                  const SizedBox(height: 14),
                  if (user != null)
                    OutlinedButton.icon(
                      onPressed: () => _handleLogout(context, isAr),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppColors.diseaseText,
                        side: const BorderSide(color: AppColors.diseaseText),
                      ),
                      icon: const Icon(Icons.logout_rounded, size: 19),
                      label: Text(
                        isAr ? 'تسجيل الخروج' : 'Sign Out',
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    )
                  else
                    FilledButton.icon(
                      onPressed: () {
                        Navigator.of(context).pushAndRemoveUntil(
                          MaterialPageRoute<void>(builder: (_) => const LoginScreen()),
                          (_) => false,
                        );
                      },
                      icon: const Icon(Icons.login_rounded, size: 19),
                      label: Text(
                        isAr ? 'تسجيل الدخول أو إنشاء حساب' : 'Sign In or Create Account',
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 14),

            // Language Card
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
                  const Row(
                    children: [
                      Icon(Icons.translate_rounded, size: 20, color: AppColors.textPrimary),
                      SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Language / اللغة',
                          style: TextStyle(
                            fontSize: 15.5,
                            fontWeight: FontWeight.w700,
                            color: AppColors.textPrimary,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(
                        child: _LanguageToggleButton(
                          label: 'English (LTR)',
                          selected: currentLang == AppLanguage.english,
                          onTap: () => languageService.setLanguage(AppLanguage.english),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _LanguageToggleButton(
                          label: 'العربية (RTL)',
                          selected: currentLang == AppLanguage.arabic,
                          onTap: () => languageService.setLanguage(AppLanguage.arabic),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),

            // Supported Crops & Model Card
            Material(
              color: AppColors.cardSurface,
              clipBehavior: Clip.antiAlias,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(18),
                side: const BorderSide(color: AppColors.cardBorder),
              ),
              child: Column(
                children: [
                  ListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                    leading: const Icon(Icons.eco_outlined, color: AppColors.primaryEmerald, size: 24),
                    title: Text(
                      isAr ? 'المحاصيل المدعومة' : 'Supported Crops',
                      style: const TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    subtitle: Text(
                      isAr
                          ? 'الطماطم، البطاطس، الفلفل الحلو، العنب'
                          : 'Tomato, Potato, Bell Pepper, Grape',
                      style: const TextStyle(fontSize: 12.5, color: AppColors.textSecondary),
                    ),
                    trailing: const Icon(Icons.chevron_right_rounded, color: AppColors.textSecondary),
                    onTap: () {
                      final openLibrary = onOpenLibrary;
                      if (openLibrary != null) {
                        openLibrary();
                        return;
                      }
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => const BrowseDiseasesScreen(),
                        ),
                      );
                    },
                  ),
                  const Divider(color: AppColors.cardBorder, height: 1),
                  ListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                    leading: const Icon(Icons.memory_rounded, color: AppColors.primaryDark, size: 24),
                    title: Text(
                      isAr ? 'نموذج الذكاء الاصطناعي المحلي' : 'On-Device AI Model',
                      style: const TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    subtitle: Text(
                      isAr
                          ? 'EfficientNet-B0 · يعمل بدون إنترنت'
                          : 'EfficientNet-B0 · TFLite Offline Ready',
                      style: const TextStyle(fontSize: 12.5, color: AppColors.textSecondary),
                    ),
                    trailing: Text(
                      isAr ? 'نشط' : 'Active',
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: AppColors.primaryEmerald,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),

            // Privacy & AI Limitations Card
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
                  Row(
                    children: [
                      const Icon(Icons.verified_user_outlined, size: 20, color: AppColors.primaryDark),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          isAr ? 'الخصوصية وحدود الذكاء الاصطناعي' : 'Privacy & AI Limitations',
                          style: const TextStyle(
                            fontSize: 15.5,
                            fontWeight: FontWeight.w700,
                            color: AppColors.textPrimary,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Text(
                    isAr
                        ? 'يتم تحليل صور الأوراق محلياً على جهازك وحفظها في سجل هاتفك فقط، ولا يتم رفعها لأي خادم دون إذنك الصريح.'
                        : 'Leaf photos are analyzed locally and stored only in your device history. Photos are never uploaded without your explicit permission.',
                    style: const TextStyle(
                      fontSize: 13.5,
                      color: AppColors.textSecondary,
                      height: 1.45,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    isAr
                        ? 'توقعات الذكاء الاصطناعي هي فحص بصري أولي ولا تغني عن الاستشارة الزراعية المتخصصة.'
                        : 'AI predictions are preliminary visual checks and do not replace professional agricultural advice.',
                    style: const TextStyle(
                      fontSize: 13.5,
                      color: AppColors.textSecondary,
                      height: 1.45,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 22),
            Center(
              child: Text(
                isAr
                    ? 'صحة النبات · الإصدار 1.0.0 (أندرويد)'
                    : 'Plant Health · Version 1.0.0 (Android)',
                style: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textSecondary,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _LanguageToggleButton extends StatelessWidget {
  const _LanguageToggleButton({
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
      borderRadius: BorderRadius.circular(12),
      child: Container(
        height: 44,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: selected ? AppColors.primaryDark : AppColors.backgroundCream,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: selected ? AppColors.primaryDark : AppColors.cardBorder,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 13.5,
            fontWeight: FontWeight.w700,
            color: selected ? Colors.white : AppColors.textPrimary,
          ),
        ),
      ),
    );
  }
}