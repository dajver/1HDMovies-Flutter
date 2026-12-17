import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';

import 'core/site.dart';
import 'data/storage.dart';
import 'screens/home_screen.dart';
import 'ui/ios_style.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();
  await Future.wait([
    SiteDomain.init(),
    FavoritesStore.instance.init(),
    ProgressStore.instance.init(),
    WatchedStore.instance.init(),
    SearchHistory.instance.init(),
  ]);
  runApp(const OneHdApp());
}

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
      home: const HomeScreen(),
    );
  }
}
