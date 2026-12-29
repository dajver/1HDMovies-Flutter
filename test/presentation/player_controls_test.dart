import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:one_hd_movies/data/providers.dart';
import 'package:one_hd_movies/data/repositories/stream_repository.dart';
import 'package:one_hd_movies/presentation/player/player_controls.dart';
import 'package:one_hd_movies/presentation/player/player_view_model.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A watch page with no servers — the view model settles without a real player.
class _NoServers implements StreamRepository {
  @override
  Future<WatchPage> watchPage(String watchUrl) async => const WatchPage([], null);
  @override
  Future<List<Never>> servers(String watchUrl) async => const [];
}

void main() {
  testWidgets('tapping Speed opens the picker panel; picking closes it', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    const args = PlayerArgs(title: 'Movie', watchUrl: 'https://1hd.one/movie/m/');
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          streamRepositoryProvider.overrideWithValue(_NoServers()),
        ],
        child: MaterialApp(
          home: Consumer(
            builder: (context, ref, _) {
              final s = ref.watch(playerViewModelProvider(args));
              return Scaffold(
                body: IosPlayerControls(state: s, vm: ref.read(playerViewModelProvider(args).notifier), onClose: () {}),
              );
            },
          ),
        ),
      ),
    );
    await tester.pump();

    await tester.tap(find.text('Speed (1x)'));
    await tester.pump(const Duration(milliseconds: 400)); // double-tap timeout
    expect(find.text('Normal'), findsOneWidget, reason: 'panel should be open');

    await tester.tap(find.text('1.5x'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Normal'), findsNothing);
    expect(find.text('Speed (1.5x)'), findsOneWidget);
  });

  testWidgets('double-tap on the right / left 40% shows +10s / −10s; the middle does nothing', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    const args = PlayerArgs(title: 'Movie', watchUrl: 'https://1hd.one/movie/m/');
    tester.view.physicalSize = const Size(1000, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          streamRepositoryProvider.overrideWithValue(_NoServers()),
        ],
        child: MaterialApp(
          home: Consumer(
            builder: (context, ref, _) {
              final s = ref.watch(playerViewModelProvider(args));
              return Scaffold(
                body: IosPlayerControls(state: s, vm: ref.read(playerViewModelProvider(args).notifier), onClose: () {}),
              );
            },
          ),
        ),
      ),
    );
    await tester.pump();

    Future<void> doubleTapAt(Offset p) async {
      await tester.tapAt(p);
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tapAt(p);
      await tester.pump(const Duration(milliseconds: 100));
    }

    await doubleTapAt(const Offset(900, 450)); // right 40%, away from the edge buttons
    expect(find.text('+10s'), findsOneWidget);
    await tester.pump(const Duration(seconds: 1)); // bubble fades out
    expect(find.text('+10s'), findsNothing);

    await doubleTapAt(const Offset(100, 450));
    expect(find.text('−10s'), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));

    await doubleTapAt(const Offset(500, 450)); // middle is reserved
    expect(find.text('+10s'), findsNothing);
    expect(find.text('−10s'), findsNothing);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('the mouse pointer hides together with the controls', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    const args = PlayerArgs(title: 'Movie', watchUrl: 'https://1hd.one/movie/m/');
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          streamRepositoryProvider.overrideWithValue(_NoServers()),
        ],
        child: MaterialApp(
          home: Consumer(
            builder: (context, ref, _) {
              final s = ref.watch(playerViewModelProvider(args));
              return Scaffold(
                body: IosPlayerControls(state: s, vm: ref.read(playerViewModelProvider(args).notifier), onClose: () {}),
              );
            },
          ),
        ),
      ),
    );
    await tester.pump();

    MouseCursor cursor() => tester
        .widgetList<MouseRegion>(
          find.descendant(of: find.byType(IosPlayerControls), matching: find.byType(MouseRegion)),
        )
        .first
        .cursor;
    expect(cursor(), MouseCursor.defer, reason: 'controls shown → normal pointer');

    // A single tap on the picture (away from the buttons) hides the controls.
    final size = tester.getSize(find.byType(IosPlayerControls));
    await tester.tapAt(Offset(size.width * 0.5, size.height * 0.75));
    await tester.pump(const Duration(milliseconds: 400)); // double-tap timeout
    expect(cursor(), SystemMouseCursors.none);

    await tester.tapAt(Offset(size.width * 0.5, size.height * 0.75));
    await tester.pump(const Duration(milliseconds: 400));
    expect(cursor(), MouseCursor.defer);
  });
}
