import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_sign_in/google_sign_in.dart';

import '../../data/providers.dart';
import '../../data/repositories/auth_repository.dart';
import '../../data/repositories/desktop_google_oauth.dart';
import '../common/sync_controller.dart';

class AccountState {
  final bool signingIn;
  final String? error;
  const AccountState({this.signingIn = false, this.error});
}

class AccountViewModel extends Notifier<AccountState> {
  @override
  AccountState build() => const AccountState();

  bool get canSignInWithGoogle => AuthRepository.isGoogleSignInSupported;
  bool get canSignInWithApple => AuthRepository.isAppleSignInSupported;
  bool get canSignIn => canSignInWithGoogle || canSignInWithApple;
  bool get canCancelSignIn => AuthRepository.canCancelGoogleSignIn;

  void cancelSignIn() => ref.read(authRepositoryProvider).cancelGoogleSignIn();

  Future<void> signInWithGoogle() => _signIn(() => ref.read(authRepositoryProvider).signInWithGoogle());

  Future<void> signInWithApple() => _signIn(() => ref.read(authRepositoryProvider).signInWithApple());

  Future<void> _signIn(Future<User> Function() signIn) async {
    if (state.signingIn) return;
    state = const AccountState(signingIn: true);
    try {
      await signIn();
      if (!ref.mounted) return;
      state = const AccountState();
      await ref.read(syncControllerProvider.notifier).syncNow();
    } on GoogleSignInException catch (e) {
      if (!ref.mounted) return;
      state = AccountState(
        error: e.code == GoogleSignInExceptionCode.canceled
            ? null
            : 'Google sign-in failed: ${e.description ?? e.code.name}',
      );
    } on DesktopSignInCancelled {
      if (ref.mounted) state = const AccountState();
    } on FirebaseAuthException catch (e) {
      if (!ref.mounted) return;
      final cancelled = e.code == 'canceled' || e.code == 'web-context-canceled' || (e.message ?? '').contains('1001');
      state = AccountState(error: cancelled ? null : 'Sign-in failed: ${e.message ?? e.code}');
    } catch (e) {
      if (ref.mounted) state = AccountState(error: 'Sign-in failed: $e');
    }
  }

  Future<void> signOut() => ref.read(authRepositoryProvider).signOut();

  void dismissError() => state = const AccountState();
}

final accountViewModelProvider = NotifierProvider.autoDispose<AccountViewModel, AccountState>(AccountViewModel.new);
