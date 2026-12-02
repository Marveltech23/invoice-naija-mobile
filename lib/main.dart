import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'core/constants.dart';
import 'screens/main_navigation_screen.dart';
import 'screens/login_screen.dart';
import 'services/supabase_service.dart';
import 'services/local_cache_service.dart';
import 'services/notification_service.dart';
import 'services/error_logger_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Capture any uncaught Flutter framework or async Dart errors into logs
  FlutterError.onError = (FlutterErrorDetails details) {
    ErrorLoggerService.maskAndLog(
      details.exception,
      stackTrace: details.stack,
      context: 'flutter_framework_error',
      metadata: {'library': details.library},
    );
  };

  PlatformDispatcher.instance.onError = (Object error, StackTrace stack) {
    ErrorLoggerService.maskAndLog(
      error,
      stackTrace: stack,
      context: 'platform_unhandled_error',
    );
    return true;
  };

  // Bound decoded image memory on budget Android devices (50 MB / 100 images max)
  PaintingBinding.instance.imageCache.maximumSizeBytes = 50 << 20;
  PaintingBinding.instance.imageCache.maximumSize = 100;

  // Initialize local offline cache & Supabase in parallel for faster cold launch
  await Future.wait([
    LocalCacheService.init(),
    Supabase.initialize(
      url: AppConstants.supabaseUrl,
      publishableKey: AppConstants.supabaseAnonKey,
    ),
  ]);

  // Initialize local notifications without blocking first-frame rendering
  InvoiceNotificationService.init().catchError((_) {});

  runApp(const InvoiceNaijaApp());
}

class InvoiceNaijaApp extends StatelessWidget {
  const InvoiceNaijaApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: AppConstants.appName,
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        primaryColor: AppConstants.primary,
        scaffoldBackgroundColor: AppConstants.slate50,
        colorScheme: ColorScheme.fromSeed(
          seedColor: AppConstants.primary,
          primary: AppConstants.primary,
          surface: Colors.white,
        ),
        fontFamily: GoogleFonts.plusJakartaSans().fontFamily,
        appBarTheme: const AppBarTheme(
          backgroundColor: Colors.white,
          elevation: 0,
          surfaceTintColor: Colors.transparent,
          iconTheme: IconThemeData(color: AppConstants.slate900),
        ),
      ),
      home: SupabaseService.isAuthenticated
          ? const MainNavigationScreen()
          : const LoginScreen(),
    );
  }
}
