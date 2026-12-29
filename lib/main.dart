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

  await SiteDomain.returnToPreferredIfNeeded();
  await container.read(linkMigrationProvider).runLocal();

  InputModeTracker.ensureInitialized();
  runApp(UncontrolledProviderScope(container: container, child: const OneHdApp()));
}

Future<void> _initFirebase() async {
  try {
    await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  } catch (e) {
    debugPrint('[firebase] init failed, sync disabled: $e');
  }
}
