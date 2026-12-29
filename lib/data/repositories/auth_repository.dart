import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:window_manager/window_manager.dart' as wm;

import 'desktop_google_oauth.dart';

/// Google / Apple → Firebase Auth. Same Firebase project as the native apps,
/// so the same account gets the same uid (and the same synced data).
///
/// Apple: the user id Apple hands out is per developer team, and this app is
/// signed with the native app's team (Z37TUFT63S) — so the same Apple ID maps
/// to the same Firebase user as on the native iOS app.
class AuthRepository {
  bool _googleReady = false;

  /// Firebase isn't initialized in unit tests; everything then reports "signed out".
  bool get _firebaseReady => Firebase.apps.isNotEmpty;

  /// Native Google sign-in on Android, iOS and macOS; on Windows a browser
  /// flow ([DesktopGoogleOAuth]).
  static bool get isGoogleSignInSupported =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS ||
          defaultTargetPlatform == TargetPlatform.macOS ||
          _usesBrowserGoogleSignIn);

  static bool get _usesBrowserGoogleSignIn => !kIsWeb && defaultTargetPlatform == TargetPlatform.windows;

  /// The browser flow can be abandoned (tab closed), so the UI offers Cancel.
  static bool get canCancelGoogleSignIn => _usesBrowserGoogleSignIn;

  void cancelGoogleSignIn() => DesktopGoogleOAuth.cancel();

  /// Native Sign in with Apple (iOS / macOS). Android and Windows would need
  /// Apple's web flow (a Services ID configured in Firebase), not set up yet.
  /// macOS release builds are shared Developer ID-signed, and Developer ID
  /// profiles can't carry the Sign in with Apple entitlement (it's absent from
  /// `macos/Runner/Release.entitlements`), so there it's debug/profile only.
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
      // The browser has the focus now; bring the app back.
      final window = wm.WindowManager.instance.getCurrent();
      if (window != null) {
        if (window.isMinimized) window.restore();
        window.focus();
      }
      final credential = GoogleAuthProvider.credential(idToken: tokens.idToken, accessToken: tokens.accessToken);
      final result = await FirebaseAuth.instance.signInWithCredential(credential);
      return result.user!;
    }
    // Client IDs come from the platform config: GIDClientID in Info.plist
    // (iOS/macOS) and default_web_client_id from google-services.json (Android).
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

  /// The plugin runs ASAuthorizationController with a nonce and passes Apple's
  /// full name (only sent on the first sign-in) into the Firebase credential.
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
