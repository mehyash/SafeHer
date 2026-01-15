import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:safeher/auth/firebase_auth_manager.dart';
import 'package:safeher/pages/login_page.dart';
import 'package:safeher/pages/dashboard_page.dart';
import 'package:safeher/pages/profile_page.dart';
import 'package:safeher/pages/guardian_dashboard_page.dart';
import 'package:safeher/pages/girl_guardians_page.dart';
import 'package:safeher/pages/girl_requests_page.dart';
import 'package:safeher/pages/girl_address_setup_page.dart';
import 'package:safeher/theme.dart';
import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
// HomePage is defined below in this file to avoid missing import issues during setup.

/// GoRouter configuration for app navigation
///
/// This uses go_router for declarative routing, which provides:
/// - Type-safe navigation
/// - Deep linking support (web URLs, app links)
/// - Easy route parameters
/// - Navigation guards and redirects
///
/// To add a new route:
/// 1. Add a route constant to AppRoutes below
/// 2. Add a GoRoute to the routes list
/// 3. Navigate using context.go() or context.push()
/// 4. Use context.pop() to go back.
class AppRouter {
  static final GoRouter router = GoRouter(
    // Start with splash screen
    initialLocation: AppRoutes.home,
    routes: [
      GoRoute(
        path: AppRoutes.home,
        name: 'home',
        pageBuilder: (context, state) => NoTransitionPage(
          child: const HomePage(),
        ),
      ),
      GoRoute(
        path: AppRoutes.login,
        name: 'login',
        pageBuilder: (context, state) => const NoTransitionPage(child: LoginPage()),
      ),
      GoRoute(
        path: AppRoutes.dashboard,
        name: 'dashboard',
        pageBuilder: (context, state) => const NoTransitionPage(child: DashboardPage()),
      ),
      GoRoute(
        path: AppRoutes.profile,
        name: 'profile',
        pageBuilder: (context, state) => const NoTransitionPage(child: ProfilePage()),
      ),
      GoRoute(
        path: AppRoutes.guardianDashboard,
        name: 'guardian_dashboard',
        pageBuilder: (context, state) => const NoTransitionPage(child: GuardianDashboardPage()),
      ),
      GoRoute(
        path: AppRoutes.girlGuardians,
        name: 'girl_guardians',
        pageBuilder: (context, state) => const NoTransitionPage(child: GirlGuardiansPage()),
      ),
      GoRoute(
        path: AppRoutes.girlRequests,
        name: 'girl_requests',
        pageBuilder: (context, state) => const NoTransitionPage(child: GirlRequestsPage()),
      ),
      GoRoute(
        path: AppRoutes.girlAddress,
        name: 'girl_address_setup',
        pageBuilder: (context, state) => const NoTransitionPage(child: GirlAddressSetupPage()),
      ),
    ],
  );
}

/// Route path constants
/// Use these instead of hard-coding route strings
class AppRoutes {
  static const String home = '/';
  static const String login = '/login';
  static const String dashboard = '/dashboard';
  static const String profile = '/profile';
  static const String guardianDashboard = '/guardian';
  static const String girlGuardians = '/girl/guardians';
  static const String girlRequests = '/girl/requests';
  static const String girlAddress = '/girl/address';
}

/// Splash screen that shows a subtle animation and auto-navigates to Login after 5s.
class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _scale;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    debugPrint('Splash: initState');
    _controller = AnimationController(vsync: this, duration: const Duration(milliseconds: 1200))..repeat(reverse: true);
    _scale = Tween<double>(begin: 0.96, end: 1.04).animate(CurvedAnimation(parent: _controller, curve: Curves.easeInOut));
    // Defer navigation until first frame to ensure context is ready
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      debugPrint('Splash: first frame rendered');
      
      // Give some time for the splash animation
      await Future.delayed(const Duration(seconds: 2));
      if (!mounted) return;

      final auth = context.read<FirebaseAuthManager>();
      final currentUser = await auth.getCurrentUser();

      if (!mounted) return;

      if (currentUser != null) {
        debugPrint('Auto-login: User found, checking profile status...');
        if (!currentUser.profileCompleted) {
          debugPrint('Auto-login: Profile incomplete, navigating to profile');
          context.goNamed('profile');
        } else {
          final role = currentUser.role;
          if (role == 'guardian') {
            debugPrint('Auto-login: Role guardian, navigating to guardian dashboard');
            context.goNamed('guardian_dashboard');
          } else {
            // Girl or unknown: ensure address is completed first
            try {
              final doc = await FirebaseFirestore.instance.collection('users').doc(currentUser.uid).get();
              final data = doc.data();
              final hasHome = (data != null) && (data['homeLocation'] != null || data['homeAddress'] != null || data['addressCompleted'] == true);
              if (!hasHome) {
                debugPrint('Auto-login: Home address missing, navigating to girl address setup');
                if (mounted) context.goNamed('girl_address_setup');
              } else {
                debugPrint('Auto-login: Role girl, navigating to dashboard');
                if (mounted) context.goNamed('dashboard');
              }
            } catch (e) {
              debugPrint('Auto-login: Failed to check home address: $e');
              if (mounted) context.goNamed('dashboard');
            }
          }
        }
      } else {
        debugPrint('Auto-login: No user found. Navigating to login…');
        context.goNamed('login');
      }
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    debugPrint('Splash: build called');
    final theme = Theme.of(context);
    return Scaffold(
      body: Stack(
        children: [
          // Bright gradient background
          Container(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                colors: [Color(0xFFEA4C89), Color(0xFFFF7A59)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
            ),
          ),
          Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ScaleTransition(
                  scale: _scale,
                  child: Container(
                    padding: const EdgeInsets.all(18),
                    decoration: BoxDecoration(
                      color: theme.colorScheme.surface.withValues(alpha: 0.9),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: theme.colorScheme.outline.withValues(alpha: 0.12)),
                    ),
                    child: Icon(Icons.shield, size: 84, color: theme.colorScheme.primary),
                  ),
                ),
                const SizedBox(height: 20),
                Text('SafeHer', style: theme.textTheme.headlineLarge?.semiBold),
                const SizedBox(height: 8),
                Text('Because Her Safety Comes First.', style: theme.textTheme.bodyMedium),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
