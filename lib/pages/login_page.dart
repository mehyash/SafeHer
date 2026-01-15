import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:safeher/auth/firebase_auth_manager.dart';
import 'package:safeher/theme.dart';

/// Login screen with modern UI. Backend not connected yet; actions print guidance.
class LoginPage extends StatefulWidget {
  const LoginPage({super.key});

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  bool _loading = false;
  String _selectedRole = 'girl'; // 'girl' or 'guardian'

  @override
  void dispose() {
    super.dispose();
  }

  Future<void> _onGoogleLogin() async {
    setState(() => _loading = true);
    try {
      final authManager = context.read<FirebaseAuthManager>();
      final user = await authManager.signInWithGoogle(context);
      
      if (user != null && mounted) {
        debugPrint('Google login successful: ${user.email}, role: $_selectedRole');
        
        // Save the selected role to Firestore (and keep user doc consistent)
        await authManager.updateUserRole(uid: user.uid, role: _selectedRole);
        
        // Check if user profile is complete
        final isFirstTime = await authManager.isFirstTimeUser(user.uid);
        if (isFirstTime) {
          context.go('/profile');
        } else {
          if (_selectedRole == 'guardian') {
            context.go('/guardian');
          } else {
            context.go('/dashboard');
          }
        }
      }
    } catch (e) {
      debugPrint('Google login error: $e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            colors: [Color(0xFFEA4C89), Color(0xFFFF7A59)],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
        ),
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 40),
            child: Column(
              children: [
                // Logo and Title
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(20),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.1),
                            blurRadius: 20,
                            offset: const Offset(0, 4),
                          ),
                        ],
                      ),
                      child: const Icon(Icons.shield, color: Color(0xFFEA4C89), size: 48),
                    ),
                  ],
                ),
                const SizedBox(height: 24),
                Text(
                  'SafeHer',
                  style: theme.textTheme.displaySmall?.copyWith(
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                    letterSpacing: 1.2,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'Your Safety, Our Priority',
                  style: theme.textTheme.titleMedium?.copyWith(
                    color: Colors.white.withValues(alpha: 0.9),
                  ),
                ),
                const Spacer(),
                
                // Role Selection
                Text(
                  'Choose Your Role',
                  style: theme.textTheme.titleLarge?.copyWith(
                    color: Colors.white,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 24),
                Row(
                  children: [
                    Expanded(
                      child: RoleCard(
                        icon: Icons.person,
                        label: 'Girl',
                        selected: _selectedRole == 'girl',
                        onTap: () => setState(() => _selectedRole = 'girl'),
                      ),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: RoleCard(
                        icon: Icons.family_restroom,
                        label: 'Guardian',
                        selected: _selectedRole == 'guardian',
                        onTap: () => setState(() => _selectedRole = 'guardian'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 48),
                
                // Google Sign-In Button
                GoogleSignInButton(
                  onPressed: _loading ? null : _onGoogleLogin,
                  loading: _loading,
                ),
                const SizedBox(height: 16),
                const Spacer(),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class RoleCard extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const RoleCard({
    super.key,
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.symmetric(vertical: 32, horizontal: 16),
        decoration: BoxDecoration(
          color: selected ? Colors.white : Colors.white.withValues(alpha: 0.2),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: selected ? const Color(0xFFEA4C89) : Colors.transparent,
            width: 3,
          ),
          boxShadow: selected
              ? [
                  BoxShadow(
                    color: Colors.white.withValues(alpha: 0.3),
                    blurRadius: 20,
                    offset: const Offset(0, 4),
                  ),
                ]
              : [],
        ),
        child: Column(
          children: [
            Icon(
              icon,
              size: 48,
              color: selected ? const Color(0xFFEA4C89) : Colors.white,
            ),
            const SizedBox(height: 12),
            Text(
              label,
              style: theme.textTheme.titleMedium?.copyWith(
                color: selected ? const Color(0xFFEA4C89) : Colors.white,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class GoogleSignInButton extends StatelessWidget {
  final VoidCallback? onPressed;
  final bool loading;
  const GoogleSignInButton({super.key, this.onPressed, this.loading = false});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SizedBox(
      width: double.infinity,
      child: ElevatedButton(
        onPressed: onPressed,
        style: ElevatedButton.styleFrom(
          backgroundColor: Colors.white,
          foregroundColor: Colors.black87,
          padding: const EdgeInsets.symmetric(vertical: 16),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          elevation: 4,
        ),
        child: loading
            ? const SizedBox(
                height: 24,
                width: 24,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Container(
                    width: 24,
                    height: 24,
                    decoration: BoxDecoration(
                      color: Colors.grey.shade100,
                      borderRadius: BorderRadius.circular(4),
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      'G',
                      style: theme.textTheme.labelLarge?.copyWith(
                        fontWeight: FontWeight.bold,
                        color: const Color(0xFFEA4C89),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Text(
                    'Sign in with Google',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}
