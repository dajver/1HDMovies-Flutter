import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'presentation/common/ios_style.dart';
import 'presentation/dashboard/dashboard_screen.dart';

class OneHdApp extends StatelessWidget {
  const OneHdApp({super.key});

  @override
  Widget build(BuildContext context) {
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
