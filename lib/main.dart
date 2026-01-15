import 'package:flutter/material.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:provider/provider.dart';
import 'package:safeher/auth/firebase_auth_manager.dart';
import 'package:safeher/firebase_options.dart';
import 'theme.dart';
import 'nav.dart';
import 'services/messaging_service.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_app_check/firebase_app_check.dart';

/// Main entry point for the application
///
/// This sets up:
/// - Firebase initialization
/// - Provider state management (AuthManager)
/// - go_router navigation
/// - Material 3 theming with light/dark modes
void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Initialize Firebase before running the app.
  // This avoids flaky auth behavior (including Google Sign-In) when Firebase isn't ready yet.
  try {
    await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
    debugPrint('Firebase initialized');
    // Initialize messaging (notifications)
    await MessagingService.instance.initLocalNotifications();
    await MessagingService.instance.requestPermission();
    final user = FirebaseAuth.instance.currentUser;
    if (user != null) {
      await MessagingService.instance.registerToken(uid: user.uid);
    }
    await MessagingService.instance.setupForegroundHandlers();
    // Ensure tokens are registered on login/logout transitions
    FirebaseAuth.instance.authStateChanges().listen((u) {
      if (u != null) {
        MessagingService.instance.registerToken(uid: u.uid);
      }
    });
  } catch (e) {
    debugPrint('Firebase initialization failed${kIsWeb ? ' (web)' : ''}: $e');
    // Continue running the app so non‑auth screens still work.
  }
  await FirebaseAppCheck.instance.activate(
    // Use .debug for development so you don't get blocked
    androidProvider: AndroidProvider.debug, 
    
    // Switch to this for release/Play Store:
    // androidProvider: AndroidProvider.playIntegrity,
    
  );
  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return Provider<FirebaseAuthManager>(
      create: (_) => FirebaseAuthManager(),
      child: MaterialApp.router(
        title: 'SafeHer',
        debugShowCheckedModeBanner: false,
        theme: lightTheme,
        darkTheme: darkTheme,
        themeMode: ThemeMode.system,
        routerConfig: AppRouter.router,
      ),
    );
  }
}
