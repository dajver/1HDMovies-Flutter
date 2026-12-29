import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../domain/catalog.dart';
import '../common/ios_style.dart';
import '../common/movie_widgets.dart';
import '../common/navigation.dart';
import '../continue_watching/continue_watching_row.dart';
import '../continue_watching/continue_watching_view_model.dart';
import '../notifications/notifications_view_model.dart';
import 'dashboard_view_model.dart';
import 'featured_carousel.dart';

/// The dashboard (`DashboardView`). UI only — data comes from
/// [dashboardViewModelProvider].
class DashboardScreen extends ConsumerWidget {
  const DashboardScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(dashboardViewModelProvider);
    final vm = ref.read(dashboardViewModelProvider.notifier);
    final regular = Ios.isRegular(context);

    return Scaffold(
      appBar: iosNavBar(
        context,
        title: '1HD Movies',
        actions: [
          BarIcon(icon: CupertinoIcons.search, tooltip: 'Search', onTap: () => AppRoutes.search(context)),
          _BellButton(unread: ref.watch(notificationsProvider.select((s) => s.unreadCount))),
          BarIcon(
            icon: CupertinoIcons.heart_fill,
            color: Ios.red,
            tooltip: 'Favorites',
            onTap: () => AppRoutes.favorites(context),
          ),
          BarIcon(
            icon: CupertinoIcons.person_crop_circle,
            tooltip: 'Settings',
            onTap: () => AppRoutes.account(context),
          ),
        ],
      ),
      body: s.isOffline
          ? ErrorRetry(message: 'Could not reach the site.', onRetry: vm.refresh)
          : RefreshIndicator(
              onRefresh: vm.refresh,
              color: Colors.white,
              backgroundColor: Ios.glass,
              child: ListView(
                padding: const EdgeInsets.symmetric(vertical: 16),
                children: _spaced([
                  if (s.homeLoading && s.featured.isEmpty)
                    SizedBox(
                      height: regular ? 380 : 220,
                      child: const Center(child: Spinner()),
                    )
                  else
                    FeaturedCarousel(
                      items: s.featured,
                      onTap: (f) => AppRoutes.watch(context, title: f.name, url: f.link, thumbnail: f.backdrop),
                    ),
                  if (ref.watch(continueWatchingProvider).isNotEmpty) const ContinueWatchingRow(),
                  MovieRow(title: 'New Releases', movies: s.newReleases),
                  MovieRow(
                    title: 'Movies',
                    movies: s.movies,
                    onSeeAll: () => AppRoutes.listing(context, ListingSource.movies),
                  ),
                  MovieRow(
                    title: 'TV Shows',
                    movies: s.tvShows,
                    onSeeAll: () => AppRoutes.listing(context, ListingSource.tvShows),
                  ),
                  for (final g in dashboardGenres)
                    MovieRow(
                      title: g.name,
                      movies: s.genreRows[g.name] ?? const [],
                      onSeeAll: () => AppRoutes.tag(context, g),
                    ),
                ]),
              ),
            ),
    );
  }

  /// `LazyVStack(spacing: 16)` — skips empty rows so gaps don't stack up.
  List<Widget> _spaced(List<Widget> children) {
    final visible = children.where((w) => !(w is MovieRow && w.movies.isEmpty)).toList();
    return [
      for (var i = 0; i < visible.length; i++) ...[if (i > 0) const SizedBox(height: 16), visible[i]],
    ];
  }
}

/// Bell with the unread-count badge (iOS dashboard toolbar).
class _BellButton extends StatelessWidget {
  final int unread;
  const _BellButton({required this.unread});

  @override
  Widget build(BuildContext context) {
    return Stack(
      clipBehavior: Clip.none,
      children: [
        BarIcon(
          icon: CupertinoIcons.bell_fill,
          tooltip: 'Notifications',
          onTap: () => AppRoutes.notifications(context),
        ),
        if (unread > 0)
          Positioned(
            right: 2,
            top: 4,
            child: IgnorePointer(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                decoration: BoxDecoration(color: Ios.red, borderRadius: BorderRadius.circular(8)),
                child: Text(
                  '${unread > 99 ? 99 : unread}',
                  style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: Colors.white),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
