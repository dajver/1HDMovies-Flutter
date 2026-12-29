import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/providers.dart';
import '../common/focusable.dart';
import '../common/inset_list.dart';
import '../common/ios_style.dart';
import '../common/navigation.dart';
import '../common/sync_controller.dart';
import 'account_view_model.dart';

/// Settings (`AccountView` on iOS): Google sign-in, Sync Now, sign out.
class AccountScreen extends ConsumerWidget {
  const AccountScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(authStateProvider).value;
    final s = ref.watch(accountViewModelProvider);
    final vm = ref.read(accountViewModelProvider.notifier);

    ref.listen(accountViewModelProvider.select((s) => s.error), (_, error) {
      if (error == null) return;
      showCupertinoDialog<void>(
        context: context,
        builder: (_) => CupertinoAlertDialog(
          title: const Text('Error'),
          content: Text(error),
          actions: [CupertinoDialogAction(onPressed: () => Navigator.pop(context), child: const Text('OK'))],
        ),
      ).then((_) => vm.dismissError());
    });

    return Scaffold(
      appBar: iosNavBar(context, title: 'Settings'),
      body: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: Ios.isRegular(context) ? 600 : double.infinity),
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              if (user == null) ..._signedOut(vm, s) else ..._signedIn(context, ref, user, vm),
              const SizedBox(height: 16),
              const IosSectionHeader('Player'),
              IosGroup(
                children: [
                  IosRow(
                    onTap: () => AppRoutes.subtitleSettings(context),
                    leading: const Icon(CupertinoIcons.captions_bubble, color: Colors.white, size: 22),
                    trailing: const Icon(CupertinoIcons.chevron_forward, color: Ios.gray, size: 16),
                    child: const Text('Subtitles', style: Ios.body),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _signedOut(AccountViewModel vm, AccountState s) => [
    const IosSectionHeader('Account'),
    IosGroup(
      children: [
        if (vm.canSignInWithGoogle)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: _SignInButton(
              loading: s.signingIn,
              onTap: vm.signInWithGoogle,
              icon: Container(
                width: 20,
                height: 20,
                decoration: const BoxDecoration(color: Ios.blue, shape: BoxShape.circle),
                alignment: Alignment.center,
                child: const Text(
                  'G',
                  style: TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.bold),
                ),
              ),
              label: 'Sign in with Google',
            ),
          ),
        if (s.signingIn && vm.canCancelSignIn)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Column(
              children: [
                Text('Finish signing in in your browser.', style: Ios.subheadline.copyWith(color: Ios.gray)),
                CupertinoButton(onPressed: vm.cancelSignIn, child: const Text('Cancel')),
              ],
            ),
          ),
        if (vm.canSignInWithApple)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: _SignInButton(
              loading: s.signingIn,
              onTap: vm.signInWithApple,
              icon: const Icon(Icons.apple, color: Colors.black, size: 22),
              label: 'Sign in with Apple',
            ),
          ),
        if (!vm.canSignIn)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Text('Sign-in on this platform is coming soon.', style: Ios.body.copyWith(color: Ios.gray)),
          ),
      ],
    ),
    const IosSectionFooter('Sign in to sync favorites, watched episodes and resume points with your other devices.'),
  ];

  List<Widget> _signedIn(BuildContext context, WidgetRef ref, User user, AccountViewModel vm) {
    final sync = ref.watch(syncControllerProvider);
    return [
      const IosSectionHeader('Account'),
      IosGroup(
        children: [
          IosRow(
            leading: const Icon(CupertinoIcons.person_crop_circle_fill, color: Ios.blue, size: 40),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if ((user.displayName ?? '').isNotEmpty)
                  Text(user.displayName!, style: Ios.body.copyWith(fontWeight: FontWeight.w500)),
                if (user.email != null) Text(user.email!, style: Ios.caption.copyWith(color: Colors.white54)),
              ],
            ),
          ),
          IosRow(
            onTap: sync.isSyncing ? null : ref.read(syncControllerProvider.notifier).syncNow,
            leading: const Icon(CupertinoIcons.arrow_2_circlepath, color: Colors.white, size: 22),
            trailing: sync.isSyncing
                ? const Spinner(radius: 9)
                : sync.lastSync == null
                ? null
                : Text(relativeTime(sync.lastSync!), style: Ios.caption.copyWith(color: Colors.white54)),
            child: const Text('Sync Now', style: Ios.body),
          ),
          IosRow(
            onTap: () => _confirmSignOut(context, vm),
            leading: const Icon(CupertinoIcons.square_arrow_right, color: Ios.red, size: 22),
            child: Text('Sign Out', style: Ios.body.copyWith(color: Ios.red)),
          ),
        ],
      ),
      if (sync.error != null) IosSectionFooter(sync.error!),
    ];
  }

  void _confirmSignOut(BuildContext context, AccountViewModel vm) {
    showCupertinoDialog<void>(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: const Text('Sign Out'),
        content: const Text('Your data stays on this device and in the cloud.'),
        actions: [
          CupertinoDialogAction(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          CupertinoDialogAction(
            isDestructiveAction: true,
            onPressed: () {
              Navigator.pop(ctx);
              vm.signOut();
            },
            child: const Text('Sign Out'),
          ),
        ],
      ),
    );
  }
}

/// White rounded button (the iOS app's Google button / `.white` Apple style).
class _SignInButton extends StatelessWidget {
  final bool loading;
  final VoidCallback onTap;
  final Widget icon;
  final String label;
  const _SignInButton({required this.loading, required this.onTap, required this.icon, required this.label});

  @override
  Widget build(BuildContext context) => IosFocusable(
    onTap: loading ? null : onTap,
    builder: (_, highlighted) => AnimatedContainer(
      duration: const Duration(milliseconds: 150),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: highlighted ? Ios.blue : Colors.white, width: 3),
      ),
      child: SizedBox(
        height: 44,
        child: Center(
          child: loading
              ? const CupertinoActivityIndicator(color: Colors.black54)
              : Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    icon,
                    const SizedBox(width: 6),
                    Text(
                      label,
                      style: Ios.body.copyWith(color: Colors.black, fontWeight: FontWeight.w500),
                    ),
                  ],
                ),
        ),
      ),
    ),
  );
}
