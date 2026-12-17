import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'data/providers.dart';
import 'presentation/common/ios_style.dart';
import 'presentation/common/sync_controller.dart';
import 'presentation/dashboard/dashboard_screen.dart';

class OneHdApp extends ConsumerStatefulWidget {
  const OneHdApp({super.key});

  @override
  ConsumerState<OneHdApp> createState() => _OneHdAppState();
}

class _OneHdAppState extends ConsumerState<OneHdApp> {
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    // Back in the foreground: pick up what other devices did meanwhile.
    _lifecycle = AppLifecycleListener(onResume: () => ref.read(syncControllerProvider.notifier).syncIfStale());
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Sync whenever a user appears: at launch (restored session) or on sign-in.
    ref.listen(authStateProvider, (prev, next) {
      final before = prev?.value?.uid;
      final now = next.value?.uid;
      if (now != null && now != before) ref.read(syncControllerProvider.notifier).syncNow();
    });

    return MaterialApp(
      title: '1HD Movies',
      debugShowCheckedModeBanner: false,
      // Same look as the SwiftUI app on every platform: pure black, iOS system
      // colors, iOS page transitions with swipe-back.
      theme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.dark,
        scaffoldBackgroundColor: Colors.black,
        canvasColor: Colors.black,
        colorScheme: const ColorScheme.dark(
          primary: Ios.red,
          secondary: Ios.blue,
          surface: Colors.black,
        ),
        splashFactory: NoSplash.splashFactory,
        highlightColor: Colors.white10,
        textSelectionTheme: const TextSelectionThemeData(cursorColor: Ios.blue),
        popupMenuTheme: const PopupMenuThemeData(color: Ios.glass),
        tooltipTheme: TooltipThemeData(
          decoration: BoxDecoration(color: Ios.glass, borderRadius: BorderRadius.circular(6)),
          textStyle: Ios.caption,
        ),
        pageTransitionsTheme: PageTransitionsTheme(builders: {
          for (final p in TargetPlatform.values) p: const CupertinoPageTransitionsBuilder(),
        }),
      ),
      home: const DashboardScreen(),
    );
  }
}
