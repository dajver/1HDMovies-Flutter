import 'package:flutter_test/flutter_test.dart';
import 'package:one_hd_movies/data/parsers/uaflix_parser.dart';
import 'package:one_hd_movies/data/parsers/uaserials_parser.dart';

void main() {
  group('UASerials', () {
    const search = '''
      <div class="short-item width-16"><div class="short-cols fx-row">
        <a class="short-img img-fit" href="https://uaserials.my/67-pustitisya-berega.html"><img alt=""></a>
        <div class="th-title truncate">Пуститися берега</div>
        <div class="th-title-oname truncate">Breaking Bad</div>
      </div></div>
      <div class="short-item width-16"><div class="short-cols fx-row">
        <a class="short-img img-fit" href="https://uaserials.my/68-pustitisya-berega-sezon-2.html"><img alt=""></a>
        <div class="th-title truncate">Пуститися берега (Сезон 2)</div>
        <div class="th-title-oname truncate">Breaking Bad</div>
      </div></div>
      <div class="short-item width-16"><div class="short-cols fx-row">
        <a class="short-img img-fit" href="https://uaserials.my/1796-el-kamino.html"><img alt=""></a>
        <div class="th-title truncate">Ель Каміно: Пуститися берега</div>
        <div class="th-title-oname truncate">El Camino: A Breaking Bad Movie</div>
      </div></div>''';

    test('search keeps exact title matches (incl. per-season pages)', () {
      expect(UaserialsParser.searchCandidates(search, 'breaking bad'), [
        'https://uaserials.my/67-pustitisya-berega.html',
        'https://uaserials.my/68-pustitisya-berega-sezon-2.html',
      ]);
      expect(UaserialsParser.searchCandidates(search, 'пуститися берега'), [
        'https://uaserials.my/67-pustitisya-berega.html',
      ]);
    });

    test('year from the "Рік:" line, ±1', () {
      const page = '<ul><li><span>Рік:</span> <a href="https://uaserials.my/year/2018/">2018</a></li></ul>';
      expect(UaserialsParser.yearMatches(page, 2018), isTrue);
      expect(UaserialsParser.yearMatches(page, 2019), isTrue);
      expect(UaserialsParser.yearMatches(page, 2021), isFalse);
      expect(UaserialsParser.yearMatches('<ul><li><span>Жанр:</span> Драма</li></ul>', 2021), isTrue);
    });

    test('player embed (lazy data-src), not the trailer', () {
      const page =
          '<iframe class="lazyload" title="Трейлер" data-src="https://hdvbua.pro/trailer/5065"></iframe>'
          '<iframe class="lazyload" title="Плеєр" data-src="https://hdvbua.pro/embed/5065/b0c42c552"></iframe>';
      expect(UaserialsParser.embedUrl(page), 'https://hdvbua.pro/embed/5065/b0c42c552');
    });
  });

  group('hdvbua playlist (N сезон → dub → N серія)', () {
    const file =
        '[{"title":"1 сезон","folder":['
        '{"title":"Субтитри","folder":[{"title":"1 серія","file":"https://s30.hdvbua.pro/a/sub/hls/index.m3u8"}]},'
        '{"title":"Так Треба Продакшн","folder":[{"title":"1 серія","file":"https://s30.hdvbua.pro/a/ttp1/hls/index.m3u8"},'
        '{"title":"2 серія","file":"https://s30.hdvbua.pro/a/ttp2/hls/index.m3u8"}]}]},'
        '{"title":"4 сезон","folder":[{"title":"Otakoi Studio","folder":[{"title":"3 серія","file":"https://s30.hdvbua.pro/a/os/hls/index.m3u8"}]}]}]';

    test('season number before the word, dubs kept, subtitles-only skipped', () {
      final eps = UaflixParser.parsePlaylist(file);
      expect(eps.map((e) => (e.season, e.episode, e.dub)).toList(), [
        (1, 1, 'Так Треба Продакшн'),
        (1, 2, 'Так Треба Продакшн'),
        (4, 3, 'Otakoi Studio'),
      ]);
    });

    test('a movie playlist drops the subtitles-only entry', () {
      const movie = '[{"title":"Субтитри","file":"https://x/sub.m3u8"},{"title":"Дубляж","file":"https://x/dub.m3u8"}]';
      final sources = UaflixParser.parseMovie(movie, referer: UaserialsParser.referer);
      expect(sources.map((s) => (s.name, s.referer)).toList(), [('Українська · Дубляж', 'https://hdvbua.pro/')]);
    });
  });
}
