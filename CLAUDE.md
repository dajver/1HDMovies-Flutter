# 1HD Movies (Flutter) — project notes

Cross-platform port (iOS, Android incl. Android TV, macOS, Windows) of the native iOS app
in `~/ios/1HDMovies` (SwiftUI, bundle `com.dajver.one.hd`, Mac = Mac Catalyst, has its own
`CLAUDE.md`). Features are usually ported **from** there: read its git log / diffs first
and mirror names (`SiteDomain`, `LinkMigration`, `UkrainianDubRepository`, …). The app
scrapes the 1hd website (no API). UI copies the SwiftUI look on every platform (black,
iOS colors, glass toolbar buttons, iOS page transitions).

- Repo: `github.com/dajver/1HDMovies-Flutter` (public), default branch `main`. The owner
  commits straight to `main`. **Commits carry only the owner's authorship** (no
  co-author trailers, no "Generated with" footers).
- Flutter 3.50.1 stable, Dart ^3.14. Imports use `package:material_ui` /
  `package:cupertino_ui` (Material/Cupertino moved out of the SDK in 3.50).
- State: Riverpod 3 (`Notifier`s). Video: media_kit (libmpv). Stream discovery:
  flutter_inappwebview 6.2.0-beta.3 (6.1.5's Android plugin breaks with AGP 9).
- IDs: iOS/macOS `com.dajver.oneHdMovies` (team `Z37TUFT63S`), Android
  `com.dajver.one_hd_movies`. Separate from the native app, so both can be installed.

## Commands
- `dart analyze` (keep at "No issues found") · `flutter test` (~103 offline tests)
- Live-site tests (skipped by default): `flutter test test/live_site_test.dart --run-skipped -t live`
  (`--plain-name "Ukrainian dub"` for just the dub sites)
- Compile checks without signing: `flutter build ios --debug --no-codesign`;
  macOS: `cd macos && xcodebuild -workspace Runner.xcworkspace -scheme Runner -configuration Debug CODE_SIGNING_ALLOWED=NO build`
  (`flutter build macos` signs; see Apple signing below). `flutter build apk --debug` ~3 min.
- Local Java = Android Studio's JBR (**Java 25**); AGP 9.3.1, Kotlin 2.4.20.
- Python with Pillow is in the user site-packages — don't run it with `-I` when you need PIL.
- `dart format -l 120` is the style used.

## Layout (lib/)
```
main.dart            SharedPreferences + SiteDomain.init + Firebase (failure → no sync), then
                     returnToPreferredIfNeeded + local LinkMigration before runApp;
                     InputModeTracker (focus highlights for TV/keyboard)
app.dart             OneHdApp: MaterialApp(home: DashboardScreen, navigatorKey), launch sync →
                     new-episode check, foreground re-sync, app_links deep-link listener
core/site_domain.dart  Config.userAgent (Windows Chrome 89 UA) + SiteDomain (live-host resolver)
core/deep_link.dart  share URL ↔ details URL
domain/              models.dart (MovieItem, FeaturedItem, TagRef, Episode, Season, MovieDetails,
                     ServerOption, SubtitleInfo, HomeContent, MediaType), catalog.dart
                     (ListingSource, dashboardGenres), filter.dart, dub.dart (WatchPageInfo,
                     DubSource), notifications.dart, subtitle_style.dart
data/network/html_client.dart  GET with UA; a failing *site* URL triggers SiteDomain.rediscover + 1 retry
data/parsers/        site_parser.dart (ALL 1hd selectors), uaflix_/uaserials_/ukrflix_parser.dart
data/repositories/   remote: catalog, title, stream, dub · local+synced: favorites, watched
                     (episodes), watched_shows, progress, notifications · settings,
                     search_history, auth, cloud_sync
data/sync/           sync_collection.dart (Firestore names), synced_store.dart (records +
                     tombstones), link_migration.dart
data/platform/       pip_service.dart, media_keys_service.dart (channels "onehd/pip", "onehd/media_keys"),
                     keep_awake_service.dart (wakelock_plus)
data/providers.dart  every repository/service is a Provider (tests override them)
presentation/        <feature>_view_model.dart (Notifier + immutable state) + <feature>_screen.dart
  common/            ios_style.dart (Ios tokens, pushIos, iosNavBar, BarIcon, GlassCircleButton,
                     showIosActions/Picker), focusable.dart (IosFocusable, FocusRing, TV input),
                     inset_list.dart (IosGroup/IosRow…), movie_widgets.dart (MovieCard/Row,
                     PosterGrid, ErrorRetry), navigation.dart (AppRoutes), library_notifiers.dart
                     (favoritesProvider, watchedProvider, watchedShowsProvider, searchHistoryProvider,
                     isFavoriteProvider…), sync_controller.dart
  dashboard/ listing/ search/ details/ favorites/ (Favorites + Watched screens)
  continue_watching/ notifications/ account/ (Settings) settings/ (subtitle style) player/
```
- Per-item view models are `autoDispose.family`: `detailsViewModelProvider(url)`,
  `listingViewModelProvider(source)`, `playerViewModelProvider(PlayerArgs)`.
- Navigation: `AppRoutes` (details, listing, tag, search, favorites, notifications, watched,
  subtitleSettings, account, watch, watchEpisode) → `pushIos` (CupertinoPageRoute).
- "Wide" (≥700pt; iPad/desktop) = `Ios.isRegular`: iPad sizes, side-by-side details.
- **Riverpod gotcha:** never read `state` (or getters using it, e.g. `hasPrevious`) inside a
  Notifier's `build()` — throws "Tried to read the state of an uninitialized provider".

## The 1hd site
- Hosts hop TLD (`1hd.one` preferred, then `1hd.art`, `1hd.cc`, … 23 candidates in
  `SiteDomain.candidateHosts`). Resolved host cached in prefs (`site.resolvedHost`); probing
  only after a failed request; redirects followed and the final host adopted; a fallback
  host is never sticky (`returnToPreferredIfNeeded`, at most every 6 h). After a move,
  `LinkMigration` re-keys local records and `CloudSyncRepository.migrateStoredLinks` cloud docs.
- URLs: home `/home`; catalogues `/movies/page/N`, `/tv-series/page/N`; tag pages
  `<path>?page=N` (`/genre/x`, `/actor/x`, `/country/x`, `/production/x`, `/year/x`,
  `/top-imdb`); filters `/filter?…` (type 2 = movies, 1 = series); search `/search?keyword=`;
  seasons `/ajax/ajax.php?episode=<seasonId>`; details `/movie/<slug>-<id>/`,
  `/series/<slug>-<id>/`, episodes `/series/<slug>-<id>/<season>-<episode>/`.
- Selectors (all in `SiteParser`): cards `div.film-list div.item-film` (img.film-thumbnail-img,
  h3.film-name a, div.film-info span.item, div.quality); carousel `div.swiper-slide`; home
  sections `section` + `h2.heading-md`; details `div.detail-elements` (.heading-xl,
  div.others div.item → div.name / div.item-body a); seasons `div.is-seasons a.ss-item[data-id]`;
  episodes `a.ep-item` (span.number, span.name); watch page `const pl_url = '…'` → server
  list `a.sv-item`. When something renders blank, curl the page with `Config.userAgent`.
- No trailers on the site → YouTube search "`title year trailer`".
- Watch page `<title>` "Watch X (2010) Online" → `WatchPageInfo` (title/year; season/episode
  from the URL) used to find dubs elsewhere.

## Playback (`presentation/player/`)
1. `PlayerViewModel` loads the watch page → servers (+ starts the dub lookup in parallel).
2. `PlayerScreen` loads the server's embed page in a hidden 2×2 InAppWebView (new key =
   fresh incognito session per attempt) with `stream_detector_js.dart` injected; it reports
   `.m3u8` / `.vtt` / `.srt` URLs. First m3u8 + 3 s settle → play with media_kit using the
   embed page as Referer/Origin. 25 s timeout or a dead stream → next server.
3. mpv non-fatal errors are ignored unless the stream never loaded (3 s check).
4. Resume (`ProgressRepository`: ≥5 s, not in last 15 s, <85%), watched mark after 5 min,
   auto-next on completion, speed 0.5–2×, subtitles (auto-on per SubtitleStyle, English first),
   Audio picker = Ukrainian dubs + the stream's own audio renditions (preferred dub /
   language remembered in SettingsRepository).
- **Screen stays on** while playing: `PlayerViewModel` toggles `KeepAwakeService` from its player's
  `playing` stream and off in `_releasePlayer`. media_kit's own `Video(wakelock:)` is turned off —
  it tracks only the player it was built with and its global counter drifted as players/views were
  recreated, so laptops' displays slept mid-film. Hand-off PiP pauses media_kit → AVPlayer keeps it on.
- Controls (`player_controls.dart`): port of iOS CustomPlayerViewController. Keys: Space,
  ←/→ ±10 s, Esc; TV remote: hidden controls → ←/→ seek, OK/↑/↓ show; double-tap sides ±10 s.
  The mouse pointer hides with the controls (`SystemMouseCursors.none` while hidden).
- **PiP**: Android = system PiP of the whole activity (auto on leaving while playing,
  `MainActivity.kt`); iOS/macOS = hand-off to a native AVPlayer (`PipBridge` in
  `ios/Runner/AppDelegate.swift` / `macos/Runner/MainFlutterWindow.swift`). Neither player
  stalls during the hand-off: media_kit keeps playing while AVPlayer loads **muted**, then pauses
  and sends `sync` (position → AVPlayer seeks + unmutes; unmutes itself after 3 s). AVPlayer's first seek is
  keyframe-tolerant (`sync` then resumes it if media_kit was playing). Keep
  `automaticallyWaitsToMinimizeStalling` on — off, a startup stall *pauses* AVPlayer; while it opens, the
  PiP button is a spinner and further clicks are ignored (`pipStarting`) — a restart used to look
  like an ignored first click. On restore
  (expand / app reopened) native sends `pipRestoring` and holds AVKit's completion handler (≤7 s)
  while `PlayerViewModel._warmUpForHandBack` buffers media_kit muted at that position; then
  `pipStopped` hands the final position back (✕ close skips the warm-up); Windows = window becomes a borderless always-on-top
  mini player (`PipService._enterMiniWindow`, window_manager). Starting PiP collapses the app
  (iOS private `suspend`, macOS miniaturize/hide).
- **macOS only**: returning to the app (Dock, ⌘-Tab, unhide) while in PiP stops PiP
  (ignored 1.5 s after start). Reopening a minimised window uses `deminiaturize` only —
  `makeKeyAndOrderFront` on it blocks the main thread for the Dock animation. `MediaKeysBridge` = MPRemoteCommandCenter + Now Playing
  (macOS only routes media keys to Now Playing apps): ⏯ in PiP drives the native player;
  ⏮/⏭ go to Dart; from PiP the next episode reopens in PiP (`_continueInPipUntil`, 60 s,
  old episode's progress saved from the hand-back position).

## Ukrainian dubs (`data/repositories/dub_repository.dart`)
Sites tried in order, first with a result wins; per-site catalog cached per session.
All use the same PlayerJS `file:` format (`UaflixParser.fileValue/parseMovie/parsePlaylist`).
**No logins** — the owner has no accounts and can't register.
1. **UAFLIX** `uafix.net`: search `index.php?do=search&subaction=search&story=` (`a.sres-wrap`
   + `h2` "Укр / English"), year from meta tags, player iframe `/vod/` (movie) or `/serial/`
   (show playlist `dub → Сезон N → Серія N`). Newer shows have **one page per episode**
   (`<show>/season-01-episode-02/`) with tabs «Плеєр 1» (dub) / «Плеєр 2 (субтитри)» (skip).
   Members-only sections (e.g. documentaries) return HTTP 403 to guests — unreachable.
2. **UASerials** `uaserials.my` (was .pro; hdvbua.pro player; `N сезон → dub → N серія`):
   results `.short-item` (`a.short-img`, `.th-title`, `.th-title-oname`), year `Рік:` li,
   iframe `data-src` with `/embed/`. Its search returns **nothing if any word is < 4 letters**
   → query with 4+ letter words only; all-short titles ("You") can't be searched.
3. **UKRFLIX** `ukrflix.com` (ashdi.vip player): search is behind Cloudflare, pages aren't →
   titles found by English slug in `sitemap.xml` → `sitemap-news-N.xml` (~29k, ~7 MB, loaded
   once per session on demand); URLs `/<section>/<id>-<slug>.html`; year = JSON-LD
   `datePublished`; slug variants with/without dots and `-YEAR`.
- Skip «Субтитри» folders/tabs (original audio + subtitles). Each dub sends its own Origin
  (from `DubSource.referer`). Season titles may be "Сезон 1" or "1 сезон".
- Ruled out: uakino.best, kinoukr.tv (Cloudflare on search). eneyida.tv, uaserial.tv reachable
  but not integrated. UAFLIX's player id isn't derivable from the page id.

## Library, sync, notifications
- Local stores in SharedPreferences (`SyncedStore`: records + tombstones). Bulk updates go through
  `batch()` (`BatchedPrefsWrites` mixin, also on `NotificationsRepository`): a sync pass writes each
  store once, and unchanged values aren't rewritten. **Windows/Linux:** shared_preferences is
  plain Dart there and every `setString` re-encodes *all* prefs and rewrites the file synchronously
  on the UI thread, so one save per record froze the app during sync (402 writes for 200 records). Cloud: Firebase
  project **`hd-movies-df708`**, shared with the native apps, `users/{uid}/<collection>`:
  `favorites` (key `linkToDetails`), `watched` (show-level, `linkToDetails`),
  `watchedEpisodes` (`episodeLink`), `playbackProgress` (`contentLink`), plus
  `episodeSnapshots` and `showNotifications`. Names/fields must match iOS `SyncCollection`.
- Rules (port of iOS FirebaseSyncService, keep identical): soft deletes (`deleted` +
  `updatedAt`), last-writer-wins by date per key, per-record ordered writes, duplicate docs
  collapsed to the newest. `SyncController` syncs at launch, on sign-in, Sync Now, and on
  foreground if stale.
- Auth: Google (Android/iOS/macOS native) and Apple (iOS/macOS; same team as the native
  app so same Firebase uid). Windows: Google via the browser (`DesktopGoogleOAuth`): opens
  `https://hd-movies-df708.web.app/desktop-signin.html?port=&state=` (native repo
  `hosting/public/`, Firebase JS SDK popup with the project's web client, config from
  `/__/firebase/init.json`) → tokens in the fragment to `http://127.0.0.1:<port>/callback` →
  `signInWithCredential`. No extra OAuth client or secrets.
- Favorites keep the native document shape; opening a favorite refreshes its stored copy.
- Continue Watching: started favorited shows (episode after the furthest watched, or the
  abandoned one), partially watched movies; ordered by last watched.
- New-episode notifications: compare favorited shows' episode lists with snapshots (first
  sighting = baseline), every 6 h per show; a show marked watched returns on a new season.
- Details open shows on the season being watched (nothing watched → first season).
- Search: live/debounced; history saved only on submit or when a result is opened.

## Sharing / deep links (`core/deep_link.dart`)
Share button (first toolbar item on details) shares
`https://hd-movies-df708.web.app/<movie|series>/<slug>/` — never the 1hd URL (not ours, no
AASA). That host is Firebase Hosting from the **native repo** (`hosting/public/`: AASA +
`desktop-signin.html` (Windows sign-in) + an `index.html` with "Open in 1HD Movies" + "Watch on the website" buttons, no auto-redirect). Incoming: share-host links, `onehd://movie/<slug>/`,
`onehd://open?url=…`, plain site links → `DetailsScreen` pushed via the navigator key.
- `app_links` plugin; Flutter's own deep linking disabled (`FlutterDeepLinkingEnabled` false in
  iOS Info.plist, `flutter_deeplinking_enabled` false in AndroidManifest) or it pushes
  `/movie/…` as a named route. macOS Universal Links forwarded in `macos/Runner/AppDelegate.swift`
  (`application(_:continue:)` → `AppLinks.shared.handleLink`).
- Android: intent filters for https share hosts (`/movie/`, `/series/`, autoVerify — needs
  `.well-known/assetlinks.json` on the host, **not done**) and `onehd://`. Windows: `onehd://` only;
  `windows/runner/main.cpp` registers it under `HKCU\Software\Classes\onehd` on every launch
  (portable zip, exe path can change) and `SendAppLinkToInstance()` forwards a link to a running
  window (WM_COPYDATA → app_links) instead of starting a second copy.
- **Open item:** the hosted AASA lists only `Z37TUFT63S.com.dajver.one.hd`; add
  `Z37TUFT63S.com.dajver.oneHdMovies` there for Universal Links to open this app.

## Apple signing
- Associated Domains (`applinks:hd-movies-df708.web.app`, `…firebaseapp.com`) is in
  `ios/Runner/Runner.entitlements` and `macos/Runner/Release.entitlements`, deliberately **not**
  in `DebugProfile.entitlements`: the App ID `com.dajver.oneHdMovies` doesn't have the
  capability yet, so signed builds with it fail ("Provisioning profile … doesn't include the
  Associated Domains capability"). Enable it in the developer portal (Xcode → Signing &
  Capabilities) — don't do that for the user without asking (changes their Apple account).
- macOS entitlements carry sandbox, network client and keychain groups; Apple sign-in only in
  `DebugProfile.entitlements`: Developer ID profiles can't have Sign in with Apple, so macOS release
  builds hide the Apple button (`AuthRepository.isAppleSignInSupported`, `kReleaseMode`).
- Sharing the Mac app: Xcode → Product → Archive (open `macos/Runner.xcworkspace`, run a `flutter build macos`
  first) → Distribute App → Direct Distribution (Developer ID + notarization). Notarization requires
  `ENABLE_HARDENED_RUNTIME = YES`, set on the Runner target's Release config only.
- Dock showing an old icon = icon cache: `lsregister -f <app>`, relaunch, `killall Dock`.

## Native code
- `ios/Runner/AppDelegate.swift`: implicit engine + `PipBridge` (FlutterSceneDelegate app).
- `macos/Runner/MainFlutterWindow.swift`: `PipBridge` (collapse/reopen, app-return restore) +
  `MediaKeysBridge`. `macos/Runner/AppDelegate.swift`: Universal Links.
- `android/.../MainActivity.kt`: PiP (aspect ratio clamped to 1:2.39–2.39:1, auto-enter on
  Android 12+, `onUserLeaveHint` on 8–11). Manifest: leanback launcher + TV banner
  (`drawable-xhdpi/tv_banner.png`), touchscreen optional, deep-link filters.
- `windows/CMakeLists.txt`: defines `_SILENCE_EXPERIMENTAL_COROUTINE_DEPRECATION_WARNINGS`
  (flutter_inappwebview_windows uses `<experimental/coroutine>`; VS 2026 rejects it, STL1011).
  Windows needs the WebView2 runtime (built into Win10/11).

## App icon
From the native app's 1024 px icon (`~/ios/1HDMovies/1HDMovies/Assets.xcassets/AppIcon.appiconset/AppIcon.png`,
"1HD" on `#1F1F1F`). iOS: all sizes; macOS: rounded Mac shape (824 px body, r≈185, shadow)
because Flutter macOS apps aren't masked; Android: legacy squares + adaptive icon
(`mipmap-anydpi-v26`, foreground logo at 52% width, background `@color/ic_launcher_background`,
monochrome); Windows `.ico` 16–256. Generator was a one-off Pillow script.

## Config files NOT in git (contain keys)
`lib/firebase_options.dart`, `android/app/google-services.json`,
`ios/Runner/GoogleService-Info.plist`, `macos/Runner/GoogleService-Info.plist` — regenerate
with `flutterfire configure --project=hd-movies-df708` (see README). The app doesn't compile
without `firebase_options.dart`.

## CI (GitHub Actions)
- `.github/workflows/windows.yml` (windows-latest): release build, MSVC runtime DLLs copied
  in, artifact `1HD-Movies-windows-x64` (unzip → `one_hd_movies.exe`), ~15–20 min.
  `.lib`/`.exp` leftovers removed. Pushes to `main` also publish a GitHub Release `windows-<run>`
  (marked latest) with `1HD-Movies-windows-x64.zip`; `install.ps1` (repo root, README
  "Installing on Windows") fetches `releases/latest/download/…` with `curl.exe` (no Mark of the
  Web → no SmartScreen prompt; the exe is unsigned) into `%LOCALAPPDATA%\1HD Movies`.
- `.github/workflows/android.yml` (ubuntu, **Java 25** — AGP 9.3 lint crashes on Java 17):
  release APK, `--build-number=<run number>`, artifact `1HD-Movies-android`.
- Both: on every push + `workflow_dispatch` (`gh workflow run windows.yml -R dajver/1HDMovies-Flutter --ref main`).
  Every push builds both → duplicate runs; consider `paths` filters.
- Secrets (base64 of the file): `FIREBASE_OPTIONS_DART`, `GOOGLE_SERVICES_JSON`,
  `ANDROID_DEBUG_KEYSTORE`. Update: `base64 -i <file> | gh secret set <NAME> -R dajver/1HDMovies-Flutter`.
- Android release builds are signed with the **debug key** (`build.gradle.kts`); CI restores
  the owner's `~/.android/debug.keystore` (SHA-1 `52:76:04:12:7D:E0:72:60:10:73:7C:E6:0B:46:91:D3:BC:4B:43:D6`,
  registered in Firebase) → Google sign-in works and CI builds install over each other.
  Google Play would need a real release key + its SHA-1 in Firebase.
- Not set up: iOS (needs certificate + profile secrets) and macOS (unsigned zip possible;
  Developer ID + notarization for wide distribution).

## Tests
`test/data/` (site/dub parsers, deep links, site domain, cloud sync with fake_cloud_firestore,
Windows Google sign-in loopback handshake with a fake url_launcher),
`test/presentation/` (view models with fakes in `fakes.dart`, widget tests for controls,
grids, action sheets), `test/live_site_test.dart` (tag `live`). Player view-model tests run
as Android, so macOS-only paths (media keys) aren't covered.
