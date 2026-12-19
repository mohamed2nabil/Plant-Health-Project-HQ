import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'services/auth_service.dart';
import 'services/api_client.dart';
import 'services/connection_status_service.dart';
import 'services/language_service.dart';
import 'services/scan_sync_service.dart';
import 'services/theme_service.dart';
import 'screens/splash_screen.dart';
import 'utils/theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final preferences = await SharedPreferences.getInstance();
  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => LanguageService(preferences)),
        ChangeNotifierProvider(create: (_) => ThemeService(preferences)),
        ChangeNotifierProvider(create: (_) => AuthService(preferences)),
        Provider<ApiClient>(create: (_) => ApiClient()),
        ChangeNotifierProvider(create: (_) => ConnectionStatusService()),
        Provider<ScanSyncService>(
          create: (context) =>
              ScanSyncService(auth: context.read<AuthService>()),
          dispose: (_, service) => service.dispose(),
        ),
      ],
      child: const CropDiseaseApp(),
    ),
  );
}

class CropDiseaseApp extends StatelessWidget {
  const CropDiseaseApp({super.key});

  @override
  Widget build(BuildContext context) {
    final language = context.watch<LanguageService>().language;
    final themeMode = context.watch<ThemeService>().themeMode;

    return MaterialApp(
      title: 'Multi Crop Disease Detector',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.lightTheme,
      darkTheme: AppTheme.darkTheme,
      themeMode: themeMode,
      locale: Locale(language.code),
      supportedLocales: const [Locale('en'), Locale('ar')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      home: const SplashScreen(),
    );
  }
}