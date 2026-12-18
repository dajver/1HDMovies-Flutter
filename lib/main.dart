import 'package:firebase_core/firebase_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app.dart';
import 'core/site_domain.dart';
import 'data/providers.dart';
import 'firebase_options.dart';
import 'presentation/common/focusable.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();
  final (prefs, _, _) = await (SharedPreferences.getInstance(), SiteDomain.init(), _initFirebase()).wait;
  final container = ProviderContainer(overrides: [sharedPreferencesProvider.overrideWithValue(prefs)]);

  // Like the iOS splash: if we're on a fallback mirror, move back to the
  // preferred domain when it serves again (at most every 6 h; free otherwise),
  // then point saved links at the live domain before anything reads them.
  await SiteDomain.returnToPreferredIfNeeded();
  await container.read(linkMigrationProvider).runLocal();

  // Focus highlights for TV remotes / keyboards (not for touch).
  InputModeTracker.ensureInitialized();
  runApp(UncontrolledProviderScope(container: container, child: const OneHdApp()));
}

/// Same Firebase project as the native iOS / Android apps (`hd-movies-df708`).
/// Browsing works without it, so a failure only disables sign-in / sync.
Future<void> _initFirebase() async {
  try {
    await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  } catch (e) {
    debugPrint('[firebase] init failed, sync disabled: $e');
  }
}
