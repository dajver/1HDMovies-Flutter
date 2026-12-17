import '../../domain/dub.dart';
import '../../domain/models.dart';
import '../network/html_client.dart';
import '../parsers/site_parser.dart';
import '../parsers/uaflix_parser.dart';

/// What a watch page offers: its streaming servers, plus title / year /
/// episode info used to look the item up elsewhere (Ukrainian dubs).
class WatchPage {
  final List<ServerOption> servers;
  final WatchPageInfo? info;
  const WatchPage(this.servers, this.info);
}

/// Streaming servers for a watch page (a movie's details URL or an episode URL).
class StreamRepository {
  StreamRepository(this._client);
  final HtmlClient _client;

  Future<WatchPage> watchPage(String watchUrl) async {
    final html = await _client.get(watchUrl);
    final info = UaflixParser.watchPageInfo(html, watchUrl);
    final listUrl = SiteParser.serverListUrl(html);
    if (listUrl == null) return WatchPage(const [], info);
    return WatchPage(SiteParser.servers(await _client.get(listUrl)), info);
  }

  Future<List<ServerOption>> servers(String watchUrl) async => (await watchPage(watchUrl)).servers;
}
