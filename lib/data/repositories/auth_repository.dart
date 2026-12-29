import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:window_manager/window_manager.dart' as wm;

import 'desktop_google_oauth.dart';

class AuthRepository {
  bool _googleReady = false;

  bool get _firebaseReady => Firebase.apps.isNotEmpty;

  static bool get isGoogleSignInSupported =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS ||
          defaultTargetPlatform == TargetPlatform.macOS ||
          _usesBrowserGoogleSignIn);

  static bool get _usesBrowserGoogleSignIn => !kIsWeb && defaultTargetPlatform == TargetPlatform.windows;

  static bool get canCancelGoogleSignIn => _usesBrowserGoogleSignIn;

  void cancelGoogleSignIn() => DesktopGoogleOAuth.cancel();

  static bool get isAppleSignInSupported =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.iOS || (defaultTargetPlatform == TargetPlatform.macOS && !kReleaseMode));

  User? get currentUser => _firebaseReady ? FirebaseAuth.instance.currentUser : null;
  String? get uid => currentUser?.uid;

  Stream<User?> authStateChanges() =>
      _firebaseReady ? FirebaseAuth.instance.authStateChanges() : Stream<User?>.value(null);

  Future<User> signInWithGoogle() async {
    if (!isGoogleSignInSupported) {
      throw UnsupportedError('Google sign-in is not available on this platform yet.');
    }
    if (_usesBrowserGoogleSignIn) {
      final tokens = await DesktopGoogleOAuth.signIn();
      final window = wm.WindowManager.instance.getCurrent();
      if (window != null) {
        if (window.isMinimized) window.restore();
        window.focus();
      }
      final credential = GoogleAuthProvider.credential(idToken: tokens.idToken, accessToken: tokens.accessToken);
      final result = await FirebaseAuth.instance.signInWithCredential(credential);
      return result.user!;
    }
    if (!_googleReady) {
      await GoogleSignIn.instance.initialize();
      _googleReady = true;
    }
    final account = await GoogleSignIn.instance.authenticate();
    final idToken = account.authentication.idToken;
    if (idToken == null) throw StateError('Google did not return an ID token.');
    final result = await FirebaseAuth.instance.signInWithCredential(GoogleAuthProvider.credential(idToken: idToken));
    return result.user!;
  }

  Future<User> signInWithApple() async {
    if (!isAppleSignInSupported) {
      throw UnsupportedError('Sign in with Apple is not available on this platform.');
    }
    final provider = AppleAuthProvider()
      ..addScope('email')
      ..addScope('name');
    final result = await FirebaseAuth.instance.signInWithProvider(provider);
    return result.user!;
  }

  Future<void> signOut() async {
    if (!_firebaseReady) return;
    await FirebaseAuth.instance.signOut();
    if (_googleReady) await GoogleSignIn.instance.signOut();
  }
}
