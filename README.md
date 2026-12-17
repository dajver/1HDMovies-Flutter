# 1HD Movies (Flutter)

Cross-platform (iOS, Android, macOS, Windows) port of the core of the iOS
`1HDMovies` app. Like the original, it scrapes the 1hd website (no API).

The UI mirrors the SwiftUI app (black background, iOS system colors, SF text
sizes/tracking, glass toolbar buttons, iOS page transitions with swipe-back) on
every platform. Shared tokens and widgets live in `lib/presentation/common/ios_style.dart`;
"wide" (≥700pt, iPad / desktop) uses the iPad sizes and the side-by-side
details layout.

## Features
- Home: featured carousel, Latest Movies / Latest TV Series / Top Rated, genre rows
- Paginated catalogue (Movies, TV Shows, any genre / actor / country / production)
- Search (live, debounced) with recent searches
- Details with clickable tags, trailer (YouTube search), seasons and episodes;
  episodes are marked watched after 5 minutes of playback
- Favorites (stored locally)
- Playback: server list, automatic fallback to the next server, subtitles,
  previous / next episode, auto-advance, resume where you stopped

Not ported (iOS-only for now): Firebase sync / Google sign-in, Continue Watching,
show-level Watched screen, notifications, Ukrainian dubs, subtitle styling, PiP.

## Architecture (MVVM + repositories, Riverpod)

Same shape as the iOS app: repositories fetch/persist, view models hold screen
state and logic, widgets only render.

```
lib/
  main.dart                 loads SharedPreferences, ProviderScope
  app.dart                  theme (iOS look)
  core/site_domain.dart     live-domain resolver (1hd.* TLD hopping), UA
  domain/                   models + ListingSource / dashboard genres
  data/
    network/html_client.dart     GET with UA + domain self-healing
    parsers/site_parser.dart     pure HTML → models (all CSS selectors live here)
    repositories/                catalog, title, stream (remote);
                                 favorites, watched, progress, search_history (local)
    providers.dart               Riverpod wiring for all of the above
  presentation/
    common/                 ios_style, cards/rows/grid, AppRoutes, library notifiers
                            (favoritesProvider, watchedProvider, searchHistoryProvider)
    dashboard/ listing/ search/ favorites/ details/ player/
                            <feature>_view_model.dart  (Notifier + immutable state)
                            <feature>_screen.dart      (ConsumerWidget, UI only)
```

- **View models** are Riverpod `Notifier`s. Per-item screens use
  `autoDispose.family` (`detailsViewModelProvider(url)`,
  `listingViewModelProvider(source)`, `playerViewModelProvider(args)`), so each
  screen gets its own instance, disposed when the screen closes.
- **Swapping implementations**: every repository is a provider; tests override
  them (`catalogRepositoryProvider.overrideWithValue(FakeCatalog())`).
- **Navigation** goes through `AppRoutes` (like the iOS `Route` enum).

### How playback works
`PlayerViewModel`: the watch page's `pl_url` gives the server list; the screen
loads the server's embed page in a 2×2 px hidden `InAppWebView` with an
injected script (`stream_detector_js.dart`, ported from `StreamDetectorWebView`)
that reports `.m3u8` and subtitle URLs back to the view model. The stream is
then played with **media_kit** (libmpv), using the embed page as `Referer` /
`Origin`; on timeout or player error it falls back to the next server. Each
attempt gets a new WebView (keyed by `detectorKey`) in incognito mode, so a
previous episode's session can't leak into the next one. The view model also
handles resume position, the 5-minute watched mark and auto-next.

## Tests
```bash
flutter test                                 # offline: parsers + view models
flutter test --run-skipped -t live           # against the live site
```
- `test/data/site_parser_test.dart` — parsers vs. minimal hand-written markup
  mirroring the site's structure (compare with the live page via curl when
  the site's markup changes)
- `test/presentation/*` — view models with fake repositories

## Run / build
```bash
flutter run -d macos            # or: -d <android device>, -d <iPhone>
flutter build apk --release
flutter build ios               # needs signing team set in Xcode (ios/Runner.xcworkspace)
flutter build macos
flutter build windows           # must be run on a Windows PC
```

### Notes
- `flutter_inappwebview` is on `6.2.0-beta.3`: 6.1.5's Android plugin doesn't
  build with AGP 9.
- Windows: needs the WebView2 runtime (built into Windows 10/11) and `nuget`
  on PATH for the first build (flutter_inappwebview downloads the WebView2 SDK).
- Bundle ID is `com.dajver.oneHdMovies` (Android: `com.dajver.one_hd_movies`), separate from the native iOS app
  (`com.dajver.one.hd`), so both can be installed at once.
- Imports use `package:material_ui` (Flutter 3.50 moved Material out of the SDK).
