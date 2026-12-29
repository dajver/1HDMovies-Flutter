import '../../core/site_domain.dart';
import '../../domain/models.dart';
import '../network/html_client.dart';
import '../parsers/site_parser.dart';

/// Movie / TV show details, including every season's episode list.
class TitleRepository {
  TitleRepository(this._client);
  final HtmlClient _client;

  Future<MovieDetails> details(String url) async {
    final link = SiteDomain.absolute(url);
    final html = await _client.get(link);
    final seasons = link.contains('/movie/')
        ? const <Season>[]
        : await Future.wait(
            SiteParser.seasonIds(html).map((s) async {
              final (id, title) = s;
              return Season(id: id, title: title, episodes: await _episodes(id));
            }),
          );
    return SiteParser.details(html, link: link, seasons: seasons);
  }

  /// A failing season shows as empty rather than failing the whole page.
  Future<List<Episode>> _episodes(String seasonId) async {
    try {
      return SiteParser.episodes(await _client.get('${SiteDomain.baseUrl}/ajax/ajax.php?episode=$seasonId'));
    } catch (_) {
      return const [];
    }
  }
}
