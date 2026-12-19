import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../services/auth_service.dart';
import '../services/language_service.dart';
import '../utils/theme.dart';
import 'home_screen.dart';

class RegisterScreen extends StatefulWidget {
  const RegisterScreen({super.key});

  @override
  State<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends State<RegisterScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();

  String _selectedFarmType = 'mixed_crops';
  bool _obscurePassword = true;
  bool _isLoading = false;

  @override
  void dispose() {
    _nameController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    _confirmPasswordController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_isLoading || !_formKey.currentState!.validate()) return;

    final isAr = context.read<LanguageService>().language.isArabic;
    final auth = context.read<AuthService>();
    setState(() => _isLoading = true);

    final error = await auth.register(
      name: _nameController.text,
      email: _emailController.text,
      password: _passwordController.text,
      farmType: _selectedFarmType,
      isAr: isAr,
    );

    if (!mounted) return;
    setState(() => _isLoading = false);

    if (error != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(error), backgroundColor: AppColors.diseaseText),
      );
      return;
    }
    if (!auth.isLoggedIn) return;

    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute<void>(builder: (_) => const HomeScreen()),
      (_) => false,
    );
  }

  @override
  Widget build(BuildContext context) {
    final isAr = context.watch<LanguageService>().language.isArabic;

    final farmTypes = [
      ('mixed_crops', isAr ? 'محاصيل متنوعة' : 'Mixed Crops'),
      ('fruits', isAr ? 'فواكه وبساتين' : 'Fruits & Orchards'),
      ('vegetables', isAr ? 'خضروات' : 'Vegetables'),
      ('field_crops', isAr ? 'محاصيل حقلية' : 'Field Crops'),
    ];

    return Scaffold(
      backgroundColor: AppColors.backgroundCream,
      appBar: AppBar(
        title: Text(
          isAr ? 'إنشاء حساب جديد' : 'Create Account',
          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 18),
        ),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 12, 24, 28),
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  isAr ? 'انضم إلى منصة صحة النبات' : 'Join Plant Health',
                  style: const TextStyle(
                    fontSize: 24,
                    fontWeight: FontWeight.w800,
                    color: AppColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  isAr
                      ? 'أنشئ حسابك لحفظ سجل الفحوصات ومتابعة محاصيلك'
                      : 'Create an account to track your crop diagnostics',
                  style: const TextStyle(
                    fontSize: 14,
                    color: AppColors.textSecondary,
                  ),
                ),
                const SizedBox(height: 22),
                Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: AppColors.cardSurface,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: AppColors.cardBorder),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      TextFormField(
                        controller: _nameController,
                        textInputAction: TextInputAction.next,
                        decoration: InputDecoration(
                          labelText: isAr ? 'الاسم الكامل' : 'Full Name',
                          prefixIcon: const Icon(Icons.person_outline_rounded),
                        ),
                        validator: (v) {
                          if (v == null || v.trim().length < 2) {
                            return isAr
                                ? 'أدخل الاسم الكامل'
                                : 'Enter your full name';
                          }
                          return null;
                        },
                      ),
                      const SizedBox(height: 16),
                      TextFormField(
                        controller: _emailController,
                        keyboardType: TextInputType.emailAddress,
                        textInputAction: TextInputAction.next,
                        decoration: InputDecoration(
                          labelText: isAr
                              ? 'البريد الإلكتروني'
                              : 'Email Address',
                          hintText: 'farmer@example.com',
                          prefixIcon: const Icon(Icons.email_outlined),
                        ),
                        validator: (v) {
                          final value = v?.trim() ?? '';
                          if (value.isEmpty) {
                            return isAr
                                ? 'أدخل البريد الإلكتروني'
                                : 'Enter your email';
                          }
                          if (!value.contains('@')) {
                            return isAr
                                ? 'أدخل بريداً إلكترونياً صحيحاً'
                                : 'Enter a valid email address';
                          }
                          return null;
                        },
                      ),
                      const SizedBox(height: 16),
                      DropdownButtonFormField<String>(
                        initialValue: _selectedFarmType,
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
                        onChanged: (val) {
                          if (val != null) {
                            setState(() => _selectedFarmType = val);
                          }
                        },
                      ),
                      const SizedBox(height: 16),
                      TextFormField(
                        controller: _passwordController,
                        obscureText: _obscurePassword,
                        textInputAction: TextInputAction.next,
                        decoration: InputDecoration(
                          labelText: isAr ? 'كلمة المرور' : 'Password',
                          prefixIcon: const Icon(Icons.lock_outline_rounded),
                          suffixIcon: IconButton(
                            onPressed: () => setState(
                              () => _obscurePassword = !_obscurePassword,
                            ),
                            icon: Icon(
                              _obscurePassword
                                  ? Icons.visibility_outlined
                                  : Icons.visibility_off_outlined,
                            ),
                          ),
                        ),
                        validator: (v) {
                          final length = v?.length ?? 0;
                          if (length < 8) {
                            return isAr
                                ? 'كلمة المرور يجب أن تكون 8 أحرف على الأقل'
                                : 'Password must be at least 8 characters';
                          }
                          if (length > 128) {
                            return isAr
                                ? 'كلمة المرور يجب ألا تتجاوز 128 حرفًا'
                                : 'Password must be 128 characters or fewer';
                          }
                          return null;
                        },
                      ),
                      const SizedBox(height: 16),
                      TextFormField(
                        controller: _confirmPasswordController,
                        obscureText: _obscurePassword,
                        textInputAction: TextInputAction.done,
                        onFieldSubmitted: (_) => _submit(),
                        decoration: InputDecoration(
                          labelText: isAr
                              ? 'تأكيد كلمة المرور'
                              : 'Confirm Password',
                          prefixIcon: const Icon(Icons.lock_reset_outlined),
                        ),
                        validator: (v) {
                          if (v != _passwordController.text) {
                            return isAr
                                ? 'كلمتا المرور غير متطابقتين'
                                : 'Passwords do not match';
                          }
                          return null;
                        },
                      ),
                      const SizedBox(height: 24),
                      SizedBox(
                        height: 50,
                        child: FilledButton(
                          onPressed: _isLoading ? null : _submit,
                          child: _isLoading
                              ? const SizedBox.square(
                                  dimension: 20,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2.2,
                                    color: Colors.white,
                                  ),
                                )
                              : Text(
                                  isAr ? 'إنشاء الحساب' : 'Create Account',
                                  style: const TextStyle(
                                    fontSize: 15.5,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
