import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:firebase_auth/firebase_auth.dart' as firebase_auth;
import 'package:google_sign_in/google_sign_in.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/services.dart';
import 'package:safeher/auth/auth_manager.dart';
import 'package:safeher/models/user_model.dart';
import 'package:safeher/services/tts_service.dart';

/// Firebase implementation of AuthManager
/// Handles email/password and Google authentication
class FirebaseAuthManager extends AuthManager with EmailSignInManager, GoogleSignInManager {
  final firebase_auth.FirebaseAuth _auth = firebase_auth.FirebaseAuth.instance;
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final GoogleSignIn _googleSignIn = GoogleSignIn(
    scopes: <String>['email', 'profile'],
  );

  DocumentReference<Map<String, dynamic>> _userDoc(String uid) => _firestore.collection('users').doc(uid);

  Future<void> ensureUserDocument({
    required firebase_auth.User firebaseUser,
    String? role,
  }) async {
    final ref = _userDoc(firebaseUser.uid);
    await _firestore.runTransaction((tx) async {
      final snap = await tx.get(ref);
      final now = FieldValue.serverTimestamp();

      if (!snap.exists) {
        tx.set(ref, {
          'uid': firebaseUser.uid,
          'email': firebaseUser.email ?? '',
          'name': firebaseUser.displayName,
          'phone': null,
          'age': null,
          'role': role,
          'profileCompleted': false,
          'emailVerified': firebaseUser.emailVerified,
          'createdAt': now,
          'updatedAt': now,
        });
      } else {
        final data = snap.data() ?? <String, dynamic>{};
        final existingRole = data['role'] as String?;
        tx.set(
          ref,
          {
            'email': firebaseUser.email ?? (data['email'] ?? ''),
            if ((data['name'] == null || (data['name'] as String?)?.isEmpty == true) && firebaseUser.displayName != null)
              'name': firebaseUser.displayName,
            'emailVerified': firebaseUser.emailVerified,
            if (role != null && role != existingRole) 'role': role,
            'updatedAt': now,
          },
          SetOptions(merge: true),
        );
      }
    });
  }

  /// Get current user stream
  Stream<UserModel?> get authStateChanges =>
      _auth.authStateChanges().asyncMap((firebaseUser) async {
        if (firebaseUser == null) return null;
        final doc = await _userDoc(firebaseUser.uid).get();
        if (doc.exists) {
          return UserModel.fromJson(doc.data()!);
        }
        await ensureUserDocument(firebaseUser: firebaseUser);
        final created = await _userDoc(firebaseUser.uid).get();
        return created.exists ? UserModel.fromJson(created.data()!) : UserModel.fromFirebaseUser(firebaseUser);
      });

  /// Get current user
  Future<UserModel?> getCurrentUser() async {
    final firebaseUser = _auth.currentUser;
    if (firebaseUser == null) return null;
    final doc = await _userDoc(firebaseUser.uid).get();
    if (doc.exists) {
      return UserModel.fromJson(doc.data()!);
    }
    await ensureUserDocument(firebaseUser: firebaseUser);
    final created = await _userDoc(firebaseUser.uid).get();
    return created.exists ? UserModel.fromJson(created.data()!) : UserModel.fromFirebaseUser(firebaseUser);
  }

  @override
  Future<UserModel?> signInWithEmail(BuildContext context, String email, String password) async {
    try {
      final credential = await _auth.signInWithEmailAndPassword(email: email, password: password);
      if (credential.user == null) return null;
      
      await ensureUserDocument(firebaseUser: credential.user!);
      final doc = await _userDoc(credential.user!.uid).get();
      final userModel = doc.exists ? UserModel.fromJson(doc.data()!) : UserModel.fromFirebaseUser(credential.user!);
      
      // Generate TTS only on first-time login (if not already generated)
      try {
        final userData = doc.data();
        final ttsGenerated = userData?['ttsGenerated'] as bool? ?? false;
        
        if (!ttsGenerated) {
          debugPrint('First-time login detected - generating TTS for ${credential.user!.uid}');
          final displayName = credential.user!.displayName ?? userModel.name ?? 'SafeHer User';
          await TtsService.instance.ensureTtsReady(
            uid: credential.user!.uid,
            displayName: displayName,
            isFirstTime: true,
          );
        } else {
          debugPrint('TTS already generated for user ${credential.user!.uid}, skipping generation');
        }
      } catch (e) {
        debugPrint('Post-login TTS prepare failed (email): $e');
      }
      return userModel;
    } on firebase_auth.FirebaseAuthException catch (e) {
      debugPrint('Sign in error: ${e.code} - ${e.message}');
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(_getErrorMessage(e.code))),
        );
      }
      return null;
    }
  }

  @override
  Future<UserModel?> createAccountWithEmail(BuildContext context, String email, String password) async {
    try {
      final credential = await _auth.createUserWithEmailAndPassword(email: email, password: password);
      if (credential.user == null) return null;
      
      await ensureUserDocument(firebaseUser: credential.user!);
      final doc = await _userDoc(credential.user!.uid).get();
      final userModel = doc.exists ? UserModel.fromJson(doc.data()!) : UserModel.fromFirebaseUser(credential.user!);
      
      // Generate TTS only on first-time signup (if not already generated)
      try {
        final userData = doc.data();
        final ttsGenerated = userData?['ttsGenerated'] as bool? ?? false;
        
        if (!ttsGenerated) {
          debugPrint('First-time signup detected - generating TTS for ${credential.user!.uid}');
          final displayName = credential.user!.displayName ?? userModel.name ?? 'SafeHer User';
          await TtsService.instance.ensureTtsReady(
            uid: credential.user!.uid,
            displayName: displayName,
            isFirstTime: true,
          );
        } else {
          debugPrint('TTS already generated for user ${credential.user!.uid}, skipping generation');
        }
      } catch (e) {
        debugPrint('Post-signup TTS prepare failed: $e');
      }
      return userModel;
    } on firebase_auth.FirebaseAuthException catch (e) {
      debugPrint('Create account error: ${e.code} - ${e.message}');
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(_getErrorMessage(e.code))),
        );
      }
      return null;
    }
  }

  @override
  Future<UserModel?> signInWithGoogle(BuildContext context) async {
    try {
      final firebase_auth.UserCredential userCredential;

      if (kIsWeb) {
        // On web, `google_sign_in` is not required; use FirebaseAuth popup.
        final provider = firebase_auth.GoogleAuthProvider();
        provider.setCustomParameters({'prompt': 'select_account'});
        userCredential = await _auth.signInWithPopup(provider);
      } else {
        // Helps show the account chooser more reliably during testing.
        // If you want silent re-login, we can remove this.
        await _googleSignIn.signOut();

        final GoogleSignInAccount? googleUser = await _googleSignIn.signIn();
        if (googleUser == null) return null;

        final GoogleSignInAuthentication googleAuth = await googleUser.authentication;
        final credential = firebase_auth.GoogleAuthProvider.credential(
          accessToken: googleAuth.accessToken,
          idToken: googleAuth.idToken,
        );
        userCredential = await _auth.signInWithCredential(credential);
      }

      if (userCredential.user == null) return null;

      await ensureUserDocument(firebaseUser: userCredential.user!);
      final doc = await _userDoc(userCredential.user!.uid).get();
      final userModel = doc.exists ? UserModel.fromJson(doc.data()!) : UserModel.fromFirebaseUser(userCredential.user!);
      
      // Generate TTS only on first-time login (if not already generated)
      try {
        final userData = doc.data();
        final ttsGenerated = userData?['ttsGenerated'] as bool? ?? false;
        
        if (!ttsGenerated) {
          debugPrint('First-time login detected - generating TTS for ${userCredential.user!.uid}');
          final displayName = userCredential.user!.displayName ?? userModel.name ?? 'SafeHer User';
          await TtsService.instance.ensureTtsReady(
            uid: userCredential.user!.uid,
            displayName: displayName,
            isFirstTime: true,
          );
        } else {
          debugPrint('TTS already generated for user ${userCredential.user!.uid}, skipping generation');
        }
      } catch (e) {
        debugPrint('Post-login TTS prepare failed (google): $e');
      }
      return userModel;
    } on firebase_auth.FirebaseAuthException catch (e) {
      debugPrint('Google sign in error: ${e.code} - ${e.message}');
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(_getErrorMessage(e.code))),
        );
      }
      return null;
    } on PlatformException catch (e, s) {
      debugPrint('Google sign in PlatformException: ${e.code} - ${e.message} - details: ${e.details}');
      debugPrintStack(label: 'PlatformException stack', stackTrace: s);
      if (context.mounted) {
        final msg = (e.message ?? '').contains('10:')
            ? "Google Sign-In isn't configured for this Android app yet (SHA-1/OAuth). Add your debug SHA-1 in Firebase Console → Project settings → Android app → SHA certificate fingerprints."
            : 'Google Sign-In failed: ${e.message ?? e.code}';
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
      }
      return null;
    } catch (e) {
      debugPrint('Google sign in error: $e');
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Failed to sign in with Google')),
        );
      }
      return null;
    }
  }

  @override
  Future signOut() async {
    final uid = _auth.currentUser?.uid;
    if (uid != null) {
      try {
        await TtsService.instance.redownloadOnLogout(uid: uid);
      } catch (e) {
        debugPrint('TTS cache cleanup on logout failed: $e');
      }
    }
    if (!kIsWeb) await _googleSignIn.signOut();
    await _auth.signOut();
  }

  @override
  Future deleteUser(BuildContext context) async {
    final user = _auth.currentUser;
    if (user != null) {
      await _userDoc(user.uid).delete();
      await user.delete();
    }
  }

  @override
  Future updateEmail({required String email, required BuildContext context}) async {
    final user = _auth.currentUser;
    if (user != null) {
      await user.verifyBeforeUpdateEmail(email);
      await _userDoc(user.uid).set({'email': email, 'updatedAt': FieldValue.serverTimestamp()}, SetOptions(merge: true));
    }
  }

  @override
  Future resetPassword({required String email, required BuildContext context}) async {
    try {
      await _auth.sendPasswordResetEmail(email: email);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Password reset email sent')),
        );
      }
    } on firebase_auth.FirebaseAuthException catch (e) {
      debugPrint('Password reset error: ${e.code}');
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(_getErrorMessage(e.code))),
        );
      }
    }
  }

  /// Check if user is logging in for the first time
  /// Returns true if profile is incomplete (missing name or phone)
  Future<bool> isFirstTimeUser(String uid) async {
    try {
      final doc = await _userDoc(uid).get();
      if (!doc.exists) return true;
      final data = doc.data();
      if (data == null) return true;
      final completed = data['profileCompleted'] as bool?;
      if (completed != null) return !completed;
      // Backwards-compatible fallback: name + phone required.
      final hasName = data['name'] != null && (data['name'] as String).isNotEmpty;
      final hasPhone = data['phone'] != null && (data['phone'] as String).isNotEmpty;
      return !hasName || !hasPhone;
    } catch (e) {
      debugPrint('Error checking first time user: $e');
      return true;
    }
  }

  /// Update user profile in Firestore
  Future<void> updateUserProfile({
    required String uid,
    required String name,
    required String phone,
    required int age,
  }) async {
    try {
      await _userDoc(uid).set(
        {
          'name': name,
          'phone': phone,
          'age': age,
          'profileCompleted': true,
          'updatedAt': FieldValue.serverTimestamp(),
        },
        SetOptions(merge: true),
      );
    } catch (e) {
      debugPrint('Error updating profile: $e');
      rethrow;
    }
  }

  /// Update user role in Firestore
  Future<void> updateUserRole({
    required String uid,
    required String role,
  }) async {
    try {
      await _userDoc(uid).set(
        {
          'role': role,
          'updatedAt': FieldValue.serverTimestamp(),
        },
        SetOptions(merge: true),
      );
    } catch (e) {
      debugPrint('Error updating role: $e');
      rethrow;
    }
  }

  String _getErrorMessage(String code) {
    switch (code) {
      case 'user-not-found':
        return 'No user found with this email';
      case 'wrong-password':
        return 'Wrong password';
      case 'email-already-in-use':
        return 'Email already in use';
      case 'weak-password':
        return 'Password is too weak';
      case 'invalid-email':
        return 'Invalid email address';
      case 'user-disabled':
        return 'This account has been disabled';
      default:
        return 'Authentication failed. Please try again.';
    }
  }
}
