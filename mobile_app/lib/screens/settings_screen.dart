import 'dart:async';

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

  Future<void> _handleEditProfile(BuildContext context, bool isAr) async {
    final auth = context.read<AuthService>();
    if (auth.currentUser == null) return;
    await showDialog<void>(
      context: context,
      builder: (_) => _EditProfileDialog(auth: auth, isAr: isAr),
    );
  }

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
                          user != null
                              ? Icons.person_rounded
                              : Icons.person_outline_rounded,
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
                  if (user != null) ...[
                    OutlinedButton.icon(
                      onPressed: () => _handleEditProfile(context, isAr),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppColors.primaryDark,
                        side: const BorderSide(color: AppColors.primaryDark),
                      ),
                      icon: const Icon(Icons.edit_outlined, size: 19),
                      label: Text(
                        isAr ? 'تعديل الملف الشخصي' : 'Edit Profile',
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                    const SizedBox(height: 10),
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
                    ),
                  ] else
                    FilledButton.icon(
                      onPressed: () {
                        Navigator.of(context).pushAndRemoveUntil(
                          MaterialPageRoute<void>(
                            builder: (_) => const LoginScreen(),
                          ),
                          (_) => false,
                        );
                      },
                      icon: const Icon(Icons.login_rounded, size: 19),
                      label: Text(
                        isAr
                            ? 'تسجيل الدخول أو إنشاء حساب'
                            : 'Sign In or Create Account',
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
                      Icon(
                        Icons.translate_rounded,
                        size: 20,
                        color: AppColors.textPrimary,
                      ),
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
                          onTap: () =>
                              languageService.setLanguage(AppLanguage.english),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _LanguageToggleButton(
                          label: 'العربية (RTL)',
                          selected: currentLang == AppLanguage.arabic,
                          onTap: () =>
                              languageService.setLanguage(AppLanguage.arabic),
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
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 6,
                    ),
                    leading: const Icon(
                      Icons.eco_outlined,
                      color: AppColors.primaryEmerald,
                      size: 24,
                    ),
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
                      style: const TextStyle(
                        fontSize: 12.5,
                        color: AppColors.textSecondary,
                      ),
                    ),
                    trailing: const Icon(
                      Icons.chevron_right_rounded,
                      color: AppColors.textSecondary,
                    ),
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
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 6,
                    ),
                    leading: const Icon(
                      Icons.memory_rounded,
                      color: AppColors.primaryDark,
                      size: 24,
                    ),
                    title: Text(
                      isAr
                          ? 'نموذج الذكاء الاصطناعي المحلي'
                          : 'On-Device AI Model',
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
                      style: const TextStyle(
                        fontSize: 12.5,
                        color: AppColors.textSecondary,
                      ),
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
                      const Icon(
                        Icons.verified_user_outlined,
                        size: 20,
                        color: AppColors.primaryDark,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          isAr
                              ? 'الخصوصية وحدود الذكاء الاصطناعي'
                              : 'Privacy & AI Limitations',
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
                        ? 'يتم تحليل صور الأوراق وحفظها محليًا على جهازك دون رفع الصور. عند تسجيل الدخول وتوفر الاتصال، تُزامَن نتائج الفحوصات مع حسابك. تُرسل أسئلة المساعد وسياق التشخيص إلى الخادم ومزود الذكاء الاصطناعي عبر الإنترنت، وقد تُحفظ المحادثات في حسابك. عند تعذر الاتصال تتوفر إرشادات محلية.'
                        : 'Leaf photos are analyzed and stored locally; photos are not uploaded. When signed in and connected, scan results sync to your account. Assistant questions and diagnosis context are sent to the backend and online AI provider, and conversations may be saved to your account. Local guidance is available when the server cannot be reached.',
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

class _EditProfileDialog extends StatefulWidget {
  const _EditProfileDialog({required this.auth, required this.isAr});

  final AuthService auth;
  final bool isAr;

  @override
  State<_EditProfileDialog> createState() => _EditProfileDialogState();
}

class _EditProfileDialogState extends State<_EditProfileDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameController;
  late final TextEditingController _emailController;
  late String _selectedFarmType;
  bool _dirty = false;
  bool _isSubmitting = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final user = widget.auth.currentUser;
    _nameController = TextEditingController(text: user?.name ?? '');
    _emailController = TextEditingController(text: user?.email ?? '');
    _selectedFarmType = _farmingTypeCode(user?.farmType);
    unawaited(_refreshProfile());
  }

  @override
  void dispose() {
    _nameController.dispose();
    _emailController.dispose();
    super.dispose();
  }

  String _farmingTypeCode(String? displayName) {
    switch (displayName) {
      case 'Fruits':
        return 'fruits';
      case 'Vegetables':
        return 'vegetables';
      case 'Field Crops':
        return 'field_crops';
      default:
        return 'mixed_crops';
    }
  }

  Future<void> _refreshProfile() async {
    final error = await widget.auth.refreshProfile(isAr: widget.isAr);
    if (!mounted) return;
    if (error != null) {
      if (!widget.auth.isLoggedIn) {
        Navigator.of(context).maybePop();
      }
      return;
    }
    if (_dirty || _isSubmitting) return;
    final user = widget.auth.currentUser;
    if (user == null) return;
    _nameController.text = user.name;
    _emailController.text = user.email;
    setState(() => _selectedFarmType = _farmingTypeCode(user.farmType));
  }

  Future<void> _submit() async {
    if (_isSubmitting || !_formKey.currentState!.validate()) return;
    final auth = widget.auth;
    if (!auth.isLoggedIn) {
      setState(
        () => _error = AuthService.authErrorMessage(
          'REGISTERED_ACCOUNT_REQUIRED',
          isAr: widget.isAr,
        ),
      );
      return;
    }
    setState(() {
      _isSubmitting = true;
      _error = null;
    });

    final error = await auth.updateProfile(
      fullName: _nameController.text.trim(),
      email: _emailController.text.trim(),
      farmingType: _selectedFarmType,
      isAr: widget.isAr,
    );

    if (!mounted) return;
    if (error != null) {
      setState(() {
        _isSubmitting = false;
        _error = error;
      });
      return;
    }
    if (!auth.isLoggedIn) {
      setState(() {
        _isSubmitting = false;
        _error = AuthService.authErrorMessage(
          'REGISTERED_ACCOUNT_REQUIRED',
          isAr: widget.isAr,
        );
      });
      return;
    }
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final isAr = widget.isAr;
    final farmTypes = [
      ('mixed_crops', isAr ? 'محاصيل متنوعة' : 'Mixed Crops'),
      ('fruits', isAr ? 'فواكه وبساتين' : 'Fruits & Orchards'),
      ('vegetables', isAr ? 'خضروات' : 'Vegetables'),
      ('field_crops', isAr ? 'محاصيل حقلية' : 'Field Crops'),
    ];

    return AlertDialog(
      backgroundColor: AppColors.cardSurface,
      surfaceTintColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      title: Text(
        isAr ? 'تعديل الملف الشخصي' : 'Edit Profile',
        style: const TextStyle(
          fontSize: 20,
          fontWeight: FontWeight.w800,
          color: AppColors.textPrimary,
        ),
      ),
      content: SingleChildScrollView(
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextFormField(
                controller: _nameController,
                enabled: !_isSubmitting,
                textInputAction: TextInputAction.next,
                onChanged: (_) => _dirty = true,
                decoration: InputDecoration(
                  labelText: isAr ? 'الاسم الكامل' : 'Full Name',
                  prefixIcon: const Icon(Icons.person_outline_rounded),
                ),
                validator: (v) {
                  final value = v?.trim() ?? '';
                  if (value.length < 2) {
                    return isAr ? 'أدخل الاسم الكامل' : 'Enter your full name';
                  }
                  if (value.length > 120) {
                    return isAr
                        ? 'الاسم الكامل يجب ألا يتجاوز 120 حرفًا'
                        : 'Full name must be 120 characters or fewer';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 14),
              TextFormField(
                controller: _emailController,
                enabled: !_isSubmitting,
                keyboardType: TextInputType.emailAddress,
                textInputAction: TextInputAction.next,
                onChanged: (_) => _dirty = true,
                decoration: InputDecoration(
                  labelText: isAr ? 'البريد الإلكتروني' : 'Email Address',
                  hintText: 'farmer@example.com',
                  prefixIcon: const Icon(Icons.email_outlined),
                ),
                validator: (v) {
                  final value = v?.trim() ?? '';
                  if (value.isEmpty) {
                    return isAr ? 'أدخل البريد الإلكتروني' : 'Enter your email';
                  }
                  if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(value)) {
                    return isAr
                        ? 'أدخل بريداً إلكترونياً صحيحاً'
                        : 'Enter a valid email address';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 14),
              DropdownButtonFormField<String>(
                initialValue: _selectedFarmType,
                isExpanded: true,
                decoration: InputDecoration(
                  labelText: isAr
                      ? 'نوع الزراعة / المحاصيل'
                      : 'Primary Crop Focus',
                  prefixIcon: const Icon(Icons.agriculture_outlined),
                ),
                items: farmTypes
                    .map(
                      (item) => DropdownMenuItem(
                        value: item.$1,
                        child: Text(item.$2),
                      ),
                    )
                    .toList(),
                onChanged: _isSubmitting
                    ? null
                    : (val) {
                        if (val != null) {
                          setState(() {
                            _selectedFarmType = val;
                            _dirty = true;
                          });
                        }
                      },
              ),
              if (_error != null) ...[
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.diseaseBg,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    _error!,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: AppColors.diseaseText,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _isSubmitting ? null : () => Navigator.of(context).pop(),
          child: Text(isAr ? 'إلغاء' : 'Cancel'),
        ),
        FilledButton(
          onPressed: _isSubmitting ? null : _submit,
          child: _isSubmitting
              ? const SizedBox.square(
                  dimension: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.2,
                    color: Colors.white,
                  ),
                )
              : Text(
                  isAr ? 'حفظ التغييرات' : 'Save Changes',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
        ),
      ],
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
