import 'package:flutter_test/flutter_test.dart';
import 'package:one_hd_movies/data/parsers/uaflix_parser.dart';

void main() {
  group('watch page info (1hd <title> + URL)', () {
    test('movie with year', () {
      final i = UaflixParser.watchPageInfo(
        '<title>1HD | Watch Inception (2010) Online free on 1HD</title>',
        'https://1hd.one/movie/inception-1/',
      )!;
      expect((i.title, i.year, i.isEpisode), ('Inception', 2010, false));
    });
    test('episode: season / episode from the URL', () {
      final i = UaflixParser.watchPageInfo(
        "<title>1HD | Watch Where's Wanda? (2024) Online free on 1HD</title>",
        'https://1hd.one/series/x-1/2-5/',
      )!;
      expect((i.title, i.season, i.episode), ("Where's Wanda?", 2, 5));
    });
    test('unrelated page → null', () {
      expect(UaflixParser.watchPageInfo('<title>Error</title>', 'https://x/'), isNull);
    });
  });

  test('normalize folds case, accents, & and punctuation', () {
    expect(UaflixParser.normalize("Ocean's Eleven"), 'oceans eleven');
    expect(UaflixParser.normalize('Fast & Furious: Hobbs'), 'fast and furious hobbs');
    expect(UaflixParser.normalize('Amélie'), 'amelie');
    expect(UaflixParser.normalize('Пуститися берега'), 'пуститися берега');
  });

  test('search keeps only exact heading matches (either language)', () {
    const html = '''
      <a class="sres-wrap" href="https://uafix.net/films/x/"><h2>Нерозказане / Untold: Breaking Badly</h2></a>
      <a class="sres-wrap" href="https://uafix.net/serials/bb/"><h2>Пуститися берега / Breaking Bad</h2></a>''';
    expect(UaflixParser.searchCandidates(html, UaflixParser.normalize('Breaking Bad')), [
      'https://uafix.net/serials/bb/',
    ]);
  });

  test('year check: ±1 accepted, mismatch rejected, unknown accepted', () {
    const page = '<meta property="og:title" content="Початок (фільм 2010) дивитись онлайн">';
    expect(UaflixParser.yearMatches(page, 2010), isTrue);
    expect(UaflixParser.yearMatches(page, 2011), isTrue);
    expect(UaflixParser.yearMatches(page, 2015), isFalse);
    expect(UaflixParser.yearMatches('<meta property="og:title" content="Серіал (1-5 сезон)">', 2008), isTrue);
  });

  test('embed + movie file', () {
    expect(UaflixParser.embedUrl('<iframe src="//zetvideo.net/vod/21098"></iframe>'), 'https://zetvideo.net/vod/21098');
    final file = UaflixParser.fileValue(
      'player({file:"https://zetvideo.net/vid/1/films/x/hls/index.m3u8", poster:"p"})',
    )!;
    final dubs = UaflixParser.parseMovie(file);
    expect(dubs.single.name, 'Українська');
    expect(dubs.single.streamUrl, 'https://zetvideo.net/vid/1/films/x/hls/index.m3u8');
  });

  test('series playlist: dub → season → episode (titles may contain apostrophes)', () {
    const html = """
      new Playerjs({file:'[{"title":"багатоголосий закадровий","folder":[
        {"title":"Сезон 1","folder":[
          {"title":"Серія 1","file":"https://z/s01e01/index.m3u8"},
          {"title":"Серія 2 — п'ятниця","file":"https://z/s01e02/index.m3u8"}]},
        {"title":"Сезон 2","folder":[{"title":"Серія 1","file":"https://z/s02e01/index.m3u8"}]}]}]'});""";
    final eps = UaflixParser.parsePlaylist(UaflixParser.fileValue(html)!);
    expect(eps.map((e) => (e.season, e.episode)), [(1, 1), (1, 2), (2, 1)]);
    expect(eps.first.dub, 'багатоголосий закадровий');
    expect(eps[1].url, 'https://z/s01e02/index.m3u8');
  });

  group('per-episode show pages (newer UAFLIX layout)', () {
    const show =
        '<a href="https://uafix.net/serials/jastrub/season-01-episode-01/">1</a>'
        '<a href="/serials/jastrub/season-01-episode-02/">2</a>';

    test('detects the layout; episode URL from the link, else built', () {
      expect(UaflixParser.hasEpisodePages(show), isTrue);
      expect(UaflixParser.hasEpisodePages('<iframe src="https://zetvideo.net/serial/1"></iframe>'), isFalse);
      const base = 'https://uafix.net/serials/jastrub/';
      expect(UaflixParser.episodePageUrl(show, base, 1, 2), 'https://uafix.net/serials/jastrub/season-01-episode-02/');
      expect(UaflixParser.episodePageUrl(show, base, 2, 7), 'https://uafix.net/serials/jastrub/season-02-episode-07/');
    });

    test('dub players only: the "(субтитри)" tab is skipped', () {
      const page =
          '<div class="fplayer tabs-box"><div class="tabs-sel">'
          '<span class="tabs-link">Плеєр 1</span><span class="tabs-link">Плеєр 2 (субтитри)</span></div>'
          '<div class="tabs-b video-box"><iframe src="https://zetvideo.net/vod/60629"></iframe></div>'
          '<div class="tabs-b video-box" style="display: none;"><iframe src="https://ashdi.vip/vod/270689"></iframe></div></div>';
      expect(UaflixParser.dubEmbeds(page), ['https://zetvideo.net/vod/60629']);
    });
  });
}
