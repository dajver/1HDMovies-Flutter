import '../../domain/models.dart';
import '../network/html_client.dart';
import '../parsers/site_parser.dart';

/// Streaming servers for a watch page (a movie's details URL or an episode URL).
class StreamRepository {
  StreamRepository(this._client);
  final HtmlClient _client;

  Future<List<ServerOption>> servers(String watchUrl) async {
    final listUrl = SiteParser.serverListUrl(await _client.get(watchUrl));
    if (listUrl == null) return const [];
    return SiteParser.servers(await _client.get(listUrl));
  }
}
