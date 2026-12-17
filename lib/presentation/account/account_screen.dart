import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/providers.dart';
import '../common/ios_style.dart';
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
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _signedOut(AccountViewModel vm, AccountState s) => [
        const _Header('Account'),
        _Group(children: [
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
                  child: const Text('G', style: TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.bold)),
                ),
                label: 'Sign in with Google',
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
        ]),
        const _Footer('Sign in to sync favorites, watched episodes and resume points with your other devices.'),
      ];

  List<Widget> _signedIn(BuildContext context, WidgetRef ref, User user, AccountViewModel vm) {
    final sync = ref.watch(syncControllerProvider);
    return [
      const _Header('Account'),
      _Group(children: [
        _Row(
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
        _Row(
          onTap: sync.isSyncing ? null : ref.read(syncControllerProvider.notifier).syncNow,
          leading: const Icon(CupertinoIcons.arrow_2_circlepath, color: Colors.white, size: 22),
          trailing: sync.isSyncing
              ? const Spinner(radius: 9)
              : sync.lastSync == null
                  ? null
                  : Text(_relative(sync.lastSync!), style: Ios.caption.copyWith(color: Colors.white54)),
          child: const Text('Sync Now', style: Ios.body),
        ),
        _Row(
          onTap: () => _confirmSignOut(context, vm),
          leading: const Icon(CupertinoIcons.square_arrow_right, color: Ios.red, size: 22),
          child: Text('Sign Out', style: Ios.body.copyWith(color: Ios.red)),
        ),
      ]),
      if (sync.error != null) _Footer(sync.error!),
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

  static String _relative(DateTime t) {
    final d = DateTime.now().difference(t);
    if (d.inMinutes < 1) return 'now';
    if (d.inHours < 1) return '${d.inMinutes} min. ago';
    if (d.inDays < 1) return '${d.inHours} hr. ago';
    if (d.inDays == 1) return 'yesterday';
    return '${d.inDays} days ago';
  }
}

// ---------------------------------------------------------- inset grouped list

class _Header extends StatelessWidget {
  final String text;
  const _Header(this.text);

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 6),
        child: Text(text.toUpperCase(), style: Ios.caption.copyWith(color: Ios.gray, fontSize: 13)),
      );
}

class _Footer extends StatelessWidget {
  final String text;
  const _Footer(this.text);

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 6, 16, 16),
        child: Text(text, style: Ios.caption.copyWith(color: Ios.gray, fontSize: 13)),
      );
}

class _Group extends StatelessWidget {
  final List<Widget> children;
  const _Group({required this.children});

  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child: Material(
          color: Ios.grayA(0.15),
          child: Column(children: [
            for (var i = 0; i < children.length; i++) ...[
              if (i > 0) Divider(height: 0.5, thickness: 0.5, indent: 16, color: Ios.grayA(0.3)),
              children[i],
            ],
          ]),
        ),
      );
}

class _Row extends StatelessWidget {
  final Widget leading;
  final Widget child;
  final Widget? trailing;
  final VoidCallback? onTap;
  const _Row({required this.leading, required this.child, this.trailing, this.onTap});

  @override
  Widget build(BuildContext context) => InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
          child: Row(children: [
            leading,
            const SizedBox(width: 12),
            Expanded(child: child),
            ?trailing,
          ]),
        ),
      );
}

/// White rounded button (the iOS app's Google button / `.white` Apple style).
class _SignInButton extends StatelessWidget {
  final bool loading;
  final VoidCallback onTap;
  final Widget icon;
  final String label;
  const _SignInButton({required this.loading, required this.onTap, required this.icon, required this.label});

  @override
  Widget build(BuildContext context) => Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(8),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: loading ? null : onTap,
          child: SizedBox(
            height: 44,
            child: Center(
              child: loading
                  ? const CupertinoActivityIndicator(color: Colors.black54)
                  : Row(mainAxisSize: MainAxisSize.min, children: [
                      icon,
                      const SizedBox(width: 6),
                      Text(label, style: Ios.body.copyWith(color: Colors.black, fontWeight: FontWeight.w500)),
                    ]),
            ),
          ),
        ),
      );
}
