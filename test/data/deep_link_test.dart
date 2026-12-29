import 'package:flutter_test/flutter_test.dart';
import 'package:one_hd_movies/core/deep_link.dart';
import 'package:one_hd_movies/core/site_domain.dart';

void main() {
  setUp(() => SiteDomain.debugReset(host: '1hd.one'));

  group('shareUrl', () {
    test('mirrors the details path on the share host', () {
      expect(
        DeepLink.shareUrl('https://1hd.one/movie/dune-123/').toString(),
        'https://hd-movies-df708.web.app/movie/dune-123/',
      );
      expect(
        DeepLink.shareUrl('/series/the-bear-42').toString(),
        'https://hd-movies-df708.web.app/series/the-bear-42/',
      );
    });

    test('episode links share the show', () {
      expect(
        DeepLink.shareUrl('https://1hd.one/series/the-bear-42/2-3/').toString(),
        'https://hd-movies-df708.web.app/series/the-bear-42/',
      );
    });

    test('non-content pages are not shareable', () {
      expect(DeepLink.shareUrl('https://1hd.one/genre/action/'), isNull);
      expect(DeepLink.shareUrl('https://1hd.one/'), isNull);
    });
  });

  group('detailsUrl', () {
    test('share-host links point at the live site', () {
      expect(
        DeepLink.detailsUrl(Uri.parse('https://hd-movies-df708.web.app/movie/dune-123/')),
        'https://1hd.one/movie/dune-123/',
      );
      expect(
        DeepLink.detailsUrl(Uri.parse('https://hd-movies-df708.firebaseapp.com/series/x-1')),
        'https://1hd.one/series/x-1/',
      );
    });

    test('onehd:// scheme, both forms', () {
      expect(DeepLink.detailsUrl(Uri.parse('onehd://movie/dune-123/')), 'https://1hd.one/movie/dune-123/');
      expect(
        DeepLink.detailsUrl(Uri.parse('onehd://open?url=${Uri.encodeComponent('https://1hd.art/series/x-1/')}')),
        'https://1hd.one/series/x-1/',
      );
    });

    test('old site hosts are re-pointed at the live one', () {
      expect(DeepLink.detailsUrl(Uri.parse('https://1hd.art/movie/dune-123/')), 'https://1hd.one/movie/dune-123/');
    });

    test('rejects other hosts, other paths and odd slugs', () {
      expect(DeepLink.detailsUrl(Uri.parse('https://example.com/movie/dune-123/')), isNull);
      expect(DeepLink.detailsUrl(Uri.parse('https://hd-movies-df708.web.app/genre/action/')), isNull);
      expect(DeepLink.detailsUrl(Uri.parse('onehd://movie/')), isNull);
      expect(DeepLink.detailsUrl(Uri.parse('onehd://movie/a%22b/')), isNull);
      expect(DeepLink.detailsUrl(Uri.parse('com.googleusercontent.apps.123:/oauth')), isNull);
    });
  });
}
