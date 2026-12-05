import 'package:material_ui/material_ui.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:firebase_core/firebase_core.dart';

import 'app_theme.dart';
import 'firebase_options.dart';
import 'screens/splash_screen.dart';
import 'services/database_service.dart';
import 'services/extra_tools.dart';
import 'services/notification_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await AppColors.initialize();

  await Firebase.initializeApp(
    options: DefaultFirebaseOptions.currentPlatform,
  );

  // Must run before any Realtime Database reference is used.
  await DatabaseService.initialize();
  if (!DatabaseService.isLoggedIn) await ExtraTools.clearWidget();

  // Notifications are optional startup functionality. A plugin/channel
  // failure must not prevent the diary itself from opening.
  try {
    await NotificationService.init();
    await NotificationService.rescheduleOnBoot();
  } catch (error, stackTrace) {
    FlutterError.reportError(
      FlutterErrorDetails(
        exception: error,
        stack: stackTrace,
        library: 'OT Diary startup',
        context: ErrorDescription('while initializing notifications'),
      ),
    );
  }

  SystemChrome.setSystemUIOverlayStyle(
    SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: AppColors.lightMode.value ? Brightness.dark : Brightness.light,
      systemNavigationBarColor: AppColors.bg,
      systemNavigationBarIconBrightness: AppColors.lightMode.value ? Brightness.dark : Brightness.light,
    ),
  );
  await SystemChrome.setPreferredOrientations(
    [DeviceOrientation.portraitUp],
  );

  runApp(const OTDiaryApp());
}

class OTDiaryApp extends StatelessWidget {
  const OTDiaryApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: AppColors.lightMode,
      builder: (context, value, child) => _buildApp(),
    );
  }

  Widget _buildApp() {
    final base = ThemeData(
      useMaterial3: true,
      brightness: AppColors.brightness,
      fontFamily: 'HindSiliguri',
      scaffoldBackgroundColor: AppColors.bg,
      colorScheme: ColorScheme.fromSeed(
        seedColor: AppColors.accent,
        brightness: AppColors.brightness,
        surface: AppColors.card,
      ).copyWith(
        primary: AppColors.accent,
        secondary: AppColors.orange,
        surface: AppColors.card,
      ),
    );

    return MaterialApp(
      title: 'OT Diary',
      debugShowCheckedModeBanner: false,
      theme: base.copyWith(
        appBarTheme: AppBarTheme(
          backgroundColor: AppColors.bg,
          foregroundColor: AppColors.text,
          elevation: 0,
          centerTitle: false,
          surfaceTintColor: Colors.transparent,
        ),
        cardTheme: CardThemeData(
          color: AppColors.card,
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(22),
            side: BorderSide(color: AppColors.border),
          ),
        ),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: AppColors.card2,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 14,
            vertical: 13,
          ),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: BorderSide(color: AppColors.border),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: BorderSide(color: AppColors.border),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: BorderSide(
              color: AppColors.accent,
              width: 1.5,
            ),
          ),
        ),
      ),
      home: const SplashScreen(),
    );
  }
}
