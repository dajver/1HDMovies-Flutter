import '../../core/site_domain.dart';
import '../../domain/catalog.dart';
import '../../domain/models.dart';
import '../network/html_client.dart';
import '../parsers/site_parser.dart';

/// Home page, paginated catalogues and search.
class CatalogRepository {
  CatalogRepository(this._client);
  final HtmlClient _client;

  Future<HomeContent> home() async => SiteParser.home(await _client.get('${SiteDomain.baseUrl}/home'));

  Future<List<MovieItem>> listing(ListingSource source, int page) async =>
      SiteParser.listing(await _client.get(pageUrl(source, page)));

  Future<List<MovieItem>> search(String keyword) async {
    final q = Uri.encodeQueryComponent(keyword.trim());
    return SiteParser.listing(await _client.get('${SiteDomain.baseUrl}/search?keyword=$q'));
  }

  static String pageUrl(ListingSource source, int page) => switch (source.kind) {
        ListingKind.movies => '${SiteDomain.baseUrl}/movies/page/$page',
        ListingKind.tvShows => '${SiteDomain.baseUrl}/tv-series/page/$page',
        ListingKind.tag => '${SiteDomain.absolute(source.url)}?page=$page',
      };
}
