/// What a 1hd watch page says about the item being played — enough to find the
/// same title on another site (iOS `WatchPageInfo`).
class WatchPageInfo {
  final String title;
  final int? year;

  /// Both set for a TV episode (from `/series/<slug>/<season>-<episode>/`).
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

/// A Ukrainian-dubbed stream of the item being played (from UAFLIX).
class DubSource {
  /// Shown in the Audio picker, e.g. "Українська · багатоголосий закадровий".
  final String name;
  final String streamUrl;

  /// Sent as Referer / Origin by the player (the embed host requires it).
  final String referer;

  const DubSource({required this.name, required this.streamUrl, required this.referer});

  @override
  bool operator ==(Object other) => other is DubSource && other.streamUrl == streamUrl;

  @override
  int get hashCode => streamUrl.hashCode;
}
