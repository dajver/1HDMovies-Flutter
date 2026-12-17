# 1HD Movies (Flutter)

Cross-platform (iOS, Android, macOS, Windows) port of the core of the iOS
`1HDMovies` app. Like the original, it scrapes the 1hd website (no API).

The UI mirrors the SwiftUI app (black background, iOS system colors, SF text
sizes/tracking, glass toolbar buttons, iOS page transitions with swipe-back) on
every platform. Shared tokens and widgets live in `lib/ui/ios_style.dart`;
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

## How playback works
`lib/screens/player_screen.dart`: the watch page's `pl_url` gives the server list;
the server's embed page is loaded in a 2×2 px hidden `InAppWebView` with an
injected script (ported from `StreamDetectorWebView`) that reports `.m3u8` and
subtitle URLs. The stream is then played with **media_kit** (libmpv), using the
embed page as the `Referer` / `Origin`. Each attempt gets a new WebView
(`ValueKey`) in incognito mode, so a previous episode's session can't leak into
the next one.

## Layout
```
lib/
  ui/ios_style.dart       iOS look: colors, text styles, nav bar, chips
  core/site.dart          UA, live-domain resolver (1hd.* TLD hopping), HTTP client
  data/scraper.dart       all HTML parsing (selectors)
  data/storage.dart       favorites, resume positions, watched episodes, search history
  models/models.dart
  screens/                home, listing, search, favorites, details, player
  widgets/movie_widgets.dart
test/scraper_live_test.dart   hits the live site — run when something renders blank
```

## Run / build
```bash
flutter run -d macos            # or: -d <android device>, -d <iPhone>
flutter build apk --release
flutter build ios               # needs signing team set in Xcode (ios/Runner.xcworkspace)
flutter build macos
flutter build windows           # must be run on a Windows PC
flutter test test/scraper_live_test.dart
```

### Notes
- `flutter_inappwebview` is on `6.2.0-beta.3`: 6.1.5's Android plugin doesn't
  build with AGP 9.
- Windows: needs the WebView2 runtime (built into Windows 10/11) and `nuget`
  on PATH for the first build (flutter_inappwebview downloads the WebView2 SDK).
- Bundle ID is `com.dajver.oneHdMovies` (Android: `com.dajver.one_hd_movies`), separate from the native iOS app
  (`com.dajver.one.hd`), so both can be installed at once.
- Imports use `package:material_ui` (Flutter 3.50 moved Material out of the SDK).
