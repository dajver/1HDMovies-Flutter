class WatchPageInfo {
  final String title;
  final int? year;

  final int? season;
  final int? episode;

  const WatchPageInfo({required this.title, this.year, this.season, this.episode});

  bool get isEpisode => season != null && episode != null;

  @override
  bool operator ==(Object other) =>
      other is WatchPageInfo &&
      other.title == title &&
      other.year == year &&
      other.season == season &&
      other.episode == episode;

  @override
  int get hashCode => Object.hash(title, year, season, episode);
}

class DubSource {
  final String name;
  final String streamUrl;

  final String referer;

  const DubSource({required this.name, required this.streamUrl, required this.referer});

  @override
  bool operator ==(Object other) => other is DubSource && other.streamUrl == streamUrl;

  @override
  int get hashCode => streamUrl.hashCode;
}
