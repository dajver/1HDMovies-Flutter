import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:one_hd_movies/data/providers.dart';
import 'package:one_hd_movies/data/repositories/title_repository.dart';
import 'package:one_hd_movies/domain/models.dart';
import 'package:one_hd_movies/presentation/common/library_notifiers.dart';
import 'package:one_hd_movies/presentation/continue_watching/continue_watching_view_model.dart';
import 'package:one_hd_movies/presentation/notifications/notifications_view_model.dart';
import 'package:shared_preferences/shared_preferences.dart';

const showLink = 'https://1hd.one/series/x/';
String ep(int e) => 'https://1hd.one/series/x/1-$e/';

MovieDetails show(int episodes) => MovieDetails(
      name: 'Show',
      thumbnail: 'p.jpg',
      link: showLink,
      type: MediaType.tvShow,
      description: '',
      quality: '',
      duration: '',
      imdb: '',
      release: '',
      genres: const [],
      casts: const [],
      countries: const [],
      productions: const [],
      years: const [],
      seasons: [
        Season(id: 's1', title: 'Season 1', episodes: [
          for (var e = 1; e <= episodes; e++) Episode(number: 'Episode $e', name: 'Name $e', link: ep(e)),
        ]),
      ],
      related: const [],
    );

/// The site, with an episode count that can grow between checks.
class FakeTitles implements TitleRepository {
  int episodes = 2;
  int calls = 0;
  @override
  Future<MovieDetails> details(String url) async {
    calls++;
    return show(episodes);
  }
}

Future<(ProviderContainer, FakeTitles)> setup() async {
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  final titles = FakeTitles();
  final c = ProviderContainer.test(overrides: [
    sharedPreferencesProvider.overrideWithValue(prefs),
    titleRepositoryProvider.overrideWithValue(titles),
  ]);
  await c.read(favoritesProvider.notifier).toggle(show(2));
  return (c, titles);
}

void main() {
  test('first check records a baseline without notifying', () async {
    final (c, _) = await setup();
    await c.read(notificationsProvider.notifier).checkForNewEpisodes();
    expect(c.read(notificationsProvider).items, isEmpty);
    expect(c.read(notificationsRepositoryProvider).snapshot(showLink)!.knownEpisodeLinks, [ep(1), ep(2)]);
  });

  test('new episodes become one notification; checks are throttled unless forced', () async {
    final (c, titles) = await setup();
    final vm = c.read(notificationsProvider.notifier);
    await vm.checkForNewEpisodes();
    titles.episodes = 4;

    await vm.checkForNewEpisodes(); // within 6 h → skipped
    expect(titles.calls, 1);
    expect(c.read(notificationsProvider).items, isEmpty);

    await vm.checkForNewEpisodes(force: true);
    final n = c.read(notificationsProvider).items.single;
    expect(n.newEpisodeCount, 2);
    expect(n.latestEpisodeNumber, 'Episode 4');
    expect(n.latestEpisodeName, 'Name 4');
    expect(c.read(notificationsProvider).unreadCount, 1);
    // The favorite's stored episode list was refreshed too.
    expect(c.read(favoritesRepositoryProvider).shows().single.episodes, hasLength(4));
  });

  test('count accumulates while unread and restarts after reading', () async {
    final (c, titles) = await setup();
    final vm = c.read(notificationsProvider.notifier);
    await vm.checkForNewEpisodes();
    titles.episodes = 3;
    await vm.checkForNewEpisodes(force: true);
    titles.episodes = 5;
    await vm.checkForNewEpisodes(force: true);
    expect(c.read(notificationsProvider).items.single.newEpisodeCount, 3);

    await vm.markAllRead();
    expect(c.read(notificationsProvider).unreadCount, 0);
    titles.episodes = 6;
    await vm.checkForNewEpisodes(force: true);
    expect(c.read(notificationsProvider).items.single.newEpisodeCount, 1);
  });

  test('a show marked watched comes back on new episodes, landing on the first new one', () async {
    final (c, titles) = await setup();
    c.listen(continueWatchingProvider, (_, _) {});
    final vm = c.read(notificationsProvider.notifier);
    await vm.checkForNewEpisodes(); // baseline: 1, 2
    await c.read(watchedProvider.notifier).markWatched(ep(1)); // only watched episode 1 …
    await c.read(watchedShowsProvider.notifier).markWatched(showLink); // … then marked the show done
    expect(c.read(continueWatchingProvider), isEmpty);

    titles.episodes = 3;
    await vm.checkForNewEpisodes(force: true);

    expect(c.read(watchedShowsProvider), isNot(contains(showLink)));
    expect(c.read(watchedProvider), containsAll([ep(1), ep(2)]), reason: 'previously known = seen');
    final item = c.read(continueWatchingProvider).single as ShowItem;
    expect(item.episode.link, ep(3));
  });
}
