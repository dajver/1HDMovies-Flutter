import 'package:flutter_test/flutter_test.dart';
import 'package:one_hd_movies/data/parsers/ukrflix_parser.dart';

void main() {
  test('sitemap index → title sitemaps; pages indexed by slug, audiobooks skipped', () {
    const index =
        '<sitemapindex><sitemap><loc>https://ukrflix.com/sitemap-main.xml</loc></sitemap>'
        '<sitemap><loc>https://ukrflix.com/sitemap-news-1.xml</loc></sitemap>'
        '<sitemap><loc>https://ukrflix.com/sitemap-news-2.xml</loc></sitemap></sitemapindex>';
    expect(UkrflixParser.titleSitemaps(index), [
      'https://ukrflix.com/sitemap-news-1.xml',
      'https://ukrflix.com/sitemap-news-2.xml',
    ]);
    final slugs = UkrflixParser.indexBySlug(
      UkrflixParser.locs('''
      <urlset><url><loc>https://ukrflix.com/filmy/6656-the-innocent.html</loc></url>
      <url><loc>https://ukrflix.com/serialy/17191-the-innocent.html</loc></url>
      <url><loc>https://ukrflix.com/serialy/14792-the-innocent-man.html</loc></url>
      <url><loc>https://ukrflix.com/audioknygy/12-the-innocent.html</loc></url></urlset>'''),
    );
    expect(slugs['the-innocent'], [
      'https://ukrflix.com/filmy/6656-the-innocent.html',
      'https://ukrflix.com/serialy/17191-the-innocent.html',
    ]);
    expect(slugs['the-innocent-man'], hasLength(1));
  });

  test('slug of a title', () {
    expect(UkrflixParser.slugs("He's Just Not That Into You"), ['hes-just-not-that-into-you']);
    expect(UkrflixParser.slugs('P.S. I Love You'), ['ps-i-love-you', 'p-s-i-love-you']);
    expect(UkrflixParser.slugs('Пуститися берега'), isEmpty);
  });

  test('year from JSON-LD datePublished, ±1', () {
    const page = '<script type="application/ld+json">{"alternateName":"The Innocent","datePublished":"2021"}</script>';
    expect(UkrflixParser.yearMatches(page, 2021), isTrue);
    expect(UkrflixParser.yearMatches(page, 2014), isFalse);
    expect(UkrflixParser.yearMatches('<html></html>', 2014), isTrue);
  });

  test('player iframe via data-src', () {
    const page = '<iframe data-src="https://ashdi.vip/serial/1042?multivoice" title="Плеєр"></iframe>';
    expect(UkrflixParser.embedUrl(page), 'https://ashdi.vip/serial/1042?multivoice');
  });
}
