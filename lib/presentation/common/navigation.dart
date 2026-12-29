import 'package:material_ui/material_ui.dart';

import '../../domain/catalog.dart';
import '../../domain/models.dart';
import '../account/account_screen.dart';
import '../details/details_screen.dart';
import '../favorites/favorites_screen.dart';
import '../favorites/watched_screen.dart';
import '../listing/listing_screen.dart';
import '../notifications/notifications_screen.dart';
import '../player/player_screen.dart';
import '../player/player_view_model.dart';
import '../search/search_screen.dart';
import '../settings/subtitle_settings_screen.dart';
import 'ios_style.dart';

/// All navigation goes through here (like the iOS app's `Route` enum).
abstract final class AppRoutes {
  static void details(BuildContext context, String link) => pushIos(context, DetailsScreen(url: link));

  static void listing(BuildContext context, ListingSource source) => pushIos(context, ListingScreen(source: source));

  static void tag(BuildContext context, TagRef tag) => listing(context, ListingSource.tag(tag));

  static void search(BuildContext context) => pushIos(context, const SearchScreen());

  static void favorites(BuildContext context) => pushIos(context, const FavoritesScreen());

  static void notifications(BuildContext context) => pushIos(context, const NotificationsScreen());

  static void watched(BuildContext context) => pushIos(context, const WatchedScreen());

  static void subtitleSettings(BuildContext context) => pushIos(context, const SubtitleSettingsScreen());

  static void account(BuildContext context) => pushIos(context, const AccountScreen());

  static void watch(BuildContext context, {required String title, required String url, String thumbnail = ''}) =>
      pushIos(
        context,
        PlayerScreen(
          args: PlayerArgs(title: title, watchUrl: url, thumbnail: thumbnail),
        ),
      );

  static void watchEpisode(
    BuildContext context, {
    required String title,
    required List<Episode> episodes,
    required int index,
  }) => pushIos(
    context,
    PlayerScreen(
      args: PlayerArgs(title: title, watchUrl: episodes[index].link, episodes: episodes, episodeIndex: index),
    ),
  );
}
