# 1HD Movies (Flutter)

Cross-platform (iOS, Android, macOS, Windows) port of the core of the iOS
`1HDMovies` app. Like the original, it scrapes the 1hd website (no API).

The UI mirrors the SwiftUI app (black background, iOS system colors, SF text
sizes/tracking, glass toolbar buttons, iOS page transitions with swipe-back) on
every platform. Shared tokens and widgets live in `lib/presentation/common/ios_style.dart`;
"wide" (≥700pt, iPad / desktop) uses the iPad sizes and the side-by-side
details layout.

## Installing on Windows

Open **PowerShell** (Start → type "PowerShell") and run:

```powershell
irm https://raw.githubusercontent.com/dajver/1HDMovies-Flutter/main/install.ps1 | iex
```

It downloads the latest build, installs it to `%LOCALAPPDATA%\1HD Movies`, adds
**1HD Movies** to the Start menu and starts it. Run the same command again to update.
No "Windows protected your PC" prompt this way (the app isn't code-signed).

Downloaded the zip in a browser instead? Right-click it → **Properties** → tick
**Unblock** → OK, then unzip — or click **More info → Run anyway** on the prompt.

## Features
- Dashboard: featured carousel, Continue Watching, New Releases, Movies,
  TV Shows and genre rows; bell with new-episode notifications
- Catalogues (Movies, TV Shows with genre / country / year / sort filters;
  any genre / actor / country / production / year)
- Search (live, debounced) with recent searches
- Details: clickable tags, trailer (YouTube search), seasons and episodes,
  favorite / watched toggles; long-press episodes or seasons to mark watched
- Favorites and a Watched screen; a favorite's episode list refreshes when
  its page is opened
- Continue Watching: next / resumed episode of started shows, half-watched
  movies (long-press: open or remove)
- New-episode notifications for favorited shows (checked every 6 h); a show
  marked watched comes back when a new season arrives
- Player (iOS-style controls): server list with automatic fallback,
  subtitles (styled in Settings), speed, Ukrainian dub (UAFLIX, then UASerials, then UKRFLIX) + Audio
  picker, ±10 s buttons and double-tap seeking, previous / next episode,
  auto-advance, resume, episodes marked watched after 5 minutes
- Google and Apple sign-in + cloud sync of favorites, watched marks, resume
  points, episode snapshots and notifications — shared with the native iOS /
  Android apps (see below)
- Site-domain resilience: follows domain moves (incl. redirects), returns from
  fallback mirrors, re-keys saved links locally and in the cloud

- Picture in Picture: Android (system PiP, automatic when leaving the app),
  iOS / macOS (hand-off to AVKit's PiP from the PiP button), Windows (the
  window becomes an always-on-top mini player). macOS: bringing the app back
  (Dock, ⌘-Tab, unhide) while in PiP moves the video back into the window
- Mac media keys (F7 / F8 / F9, ⏮ ⏯ ⏭): play / pause even when the app isn't
  focused or the video is in PiP; previous / next episode — from PiP the next
  episode carries on in PiP
- Sharing: the details screen's share button sends
  `https://hd-movies-df708.web.app/<movie|series>/<slug>/` (same links as the
  native app — they open the app when installed, else the website);
  `onehd://` links and plain site links open the details screen too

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

## Firebase (shared with the native apps)

Same Firebase project as the native apps: **`hd-movies-df708`**. The Flutter
app is registered there as its own apps (Android `com.dajver.one_hd_movies`,
iOS/macOS `com.dajver.oneHdMovies`, plus a web app used by Windows), so it
installs next to the native apps while reading/writing the same
`users/{uid}/…` data.

**The Firebase config files are not in the repo** (they contain API keys):
`lib/firebase_options.dart`, `android/app/google-services.json`,
`{ios,macos}/Runner/GoogleService-Info.plist`. After cloning, generate them
(needs access to the Firebase project):

```bash
dart pub global activate flutterfire_cli
firebase login
flutterfire configure --project=hd-movies-df708 --platforms=android,ios,macos,windows \
  --android-package-name=com.dajver.one_hd_movies \
  --ios-bundle-id=com.dajver.oneHdMovies --macos-bundle-id=com.dajver.oneHdMovies --yes
```

The app won't compile without `lib/firebase_options.dart`.

- **Sync rules** (`data/repositories/cloud_sync_repository.dart`) are a port of
  iOS `FirebaseSyncService` and must stay identical: soft deletes
  (`deleted` + `updatedAt`), last-writer-wins per key, per-record ordered
  writes. Synced: `favorites`, `watched`, `watchedEpisodes`,
  `playbackProgress`, `episodeSnapshots`, `showNotifications`.
- **Android Google sign-in** needs each signing key's SHA-1 on the Firebase
  Android app (debug key added). Add the release key's before shipping:
  `firebase apps:android:sha:create <app-id> <sha1>`.
- **Sign in with Apple** (iOS / macOS, native): the app is signed with the
  native app's team `Z37TUFT63S`, and Apple user ids are per team — so the
  same Apple ID is the same Firebase user as on the native iOS app. Keep that
  team. Android / Windows would need Apple's web flow (Services ID + key in
  Firebase → Authentication → Apple), not configured.
- **macOS** signs with team `Z37TUFT63S` (keychain sharing is required by
  Firebase Auth / Google Sign-In).
- **Windows**: Firebase works; Google sign-in needs a browser OAuth flow
  (not implemented yet), so sync is unavailable there for now.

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
