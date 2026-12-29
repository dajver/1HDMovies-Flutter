import 'dart:async';

import 'package:app_links/app_links.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'core/deep_link.dart';
import 'data/providers.dart';
import 'presentation/details/details_screen.dart';
import 'presentation/common/ios_style.dart';
import 'presentation/common/sync_controller.dart';
import 'presentation/notifications/notifications_view_model.dart';
import 'presentation/dashboard/dashboard_screen.dart';

class OneHdApp extends ConsumerStatefulWidget {
  const OneHdApp({super.key});

  @override
  ConsumerState<OneHdApp> createState() => _OneHdAppState();
}

class _OneHdAppState extends ConsumerState<OneHdApp> {
  late final AppLifecycleListener _lifecycle;
  final _navigator = GlobalKey<NavigatorState>();
  StreamSubscription<Uri>? _links;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: () => ref.read(syncControllerProvider.notifier).syncIfStale());
    _listenForDeepLinks();
    _startup();
  }

  void _listenForDeepLinks() {
    try {
      _links = AppLinks().uriLinkStream.listen(_openDeepLink, onError: (Object e) => debugPrint('[deeplink] $e'));
    } catch (e) {
      debugPrint('[deeplink] unavailable: $e');
    }
  }

  void _openDeepLink(Uri uri) {
    final details = DeepLink.detailsUrl(uri);
    if (details == null) return;
    void push() => _navigator.currentState?.push(CupertinoPageRoute(builder: (_) => DetailsScreen(url: details)));
    if (_navigator.currentState != null) {
      push();
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) => push());
    }
  }

  Future<void> _startup() async {
    try {
      final user = await ref.read(authStateProvider.future).timeout(const Duration(seconds: 5));
      if (user != null) await ref.read(syncControllerProvider.notifier).syncNow();
    } catch (_) {}
    if (mounted) await ref.read(notificationsProvider.notifier).checkForNewEpisodes();
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _links?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(authStateProvider, (prev, next) {
      final before = prev?.value?.uid;
      final now = next.value?.uid;
      if (now != null && now != before) ref.read(syncControllerProvider.notifier).syncNow();
    });

    return MaterialApp(
      navigatorKey: _navigator,
      title: '1HD Movies',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.dark,
        scaffoldBackgroundColor: Colors.black,
        canvasColor: Colors.black,
        colorScheme: const ColorScheme.dark(primary: Ios.red, secondary: Ios.blue, surface: Colors.black),
        splashFactory: NoSplash.splashFactory,
        highlightColor: Colors.white10,
        textSelectionTheme: const TextSelectionThemeData(cursorColor: Ios.blue),
        popupMenuTheme: const PopupMenuThemeData(color: Ios.glass),
        tooltipTheme: TooltipThemeData(
          decoration: BoxDecoration(color: Ios.glass, borderRadius: BorderRadius.circular(6)),
          textStyle: Ios.caption,
        ),
        pageTransitionsTheme: PageTransitionsTheme(
          builders: {for (final p in TargetPlatform.values) p: const CupertinoPageTransitionsBuilder()},
        ),
      ),
      home: const DashboardScreen(),
    );
  }
}
