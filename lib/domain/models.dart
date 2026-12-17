enum MediaType { movie, tvShow }

/// A card in any listing (home rows, catalogue pages, search, favorites).
class MovieItem {
  final String name;
  final String thumbnail;
  final String link;
  final MediaType type;
  final String quality;

  /// Year for movies, "SS 2 / EPS 8" for shows.
  final String info;

  const MovieItem({
    required this.name,
    required this.thumbnail,
    required this.link,
    required this.type,
    this.quality = '',
    this.info = '',
  });

  Map<String, dynamic> toJson() => {
        'name': name,
        'thumbnail': thumbnail,
        'link': link,
        'type': type.name,
        'quality': quality,
        'info': info,
      };

  factory MovieItem.fromJson(Map<String, dynamic> j) => MovieItem(
        name: j['name'] ?? '',
        thumbnail: j['thumbnail'] ?? '',
        link: j['link'] ?? '',
        type: j['type'] == MediaType.movie.name ? MediaType.movie : MediaType.tvShow,
        quality: j['quality'] ?? '',
        info: j['info'] ?? '',
      );
}

/// A slide of the home-page carousel.
class FeaturedItem {
  final String name;
  final String backdrop;
  final String link;
  final String info;
  final String description;

  const FeaturedItem({
    required this.name,
    required this.backdrop,
    required this.link,
    required this.info,
    required this.description,
  });
}

/// A clickable listing reference (genre, actor, country, production, year).
class TagRef {
  final String name;

  /// Absolute URL, or a site-relative path (resolved against the live domain).
  final String url;
  const TagRef(this.name, this.url);

  @override
  bool operator ==(Object other) => other is TagRef && other.name == name && other.url == url;

  @override
  int get hashCode => Object.hash(name, url);
}

class Episode {
  final String number;
  final String name;
  final String link;
  const Episode({required this.number, required this.name, required this.link});

  String get label => name.isEmpty ? number : '$number · $name';
}

class Season {
  final String id;
  final String title;
  final List<Episode> episodes;
  const Season({required this.id, required this.title, required this.episodes});
}

class MovieDetails {
  final String name;
  final String thumbnail;
  final String link;
  final MediaType type;
  final String description;
  final String quality;
  final String duration;
  final String imdb;
  final String release;
  final List<TagRef> genres;
  final List<TagRef> casts;
  final List<TagRef> countries;
  final List<TagRef> productions;
  final List<TagRef> years;
  final List<Season> seasons;
  final List<MovieItem> related;

  const MovieDetails({
    required this.name,
    required this.thumbnail,
    required this.link,
    required this.type,
    required this.description,
    required this.quality,
    required this.duration,
    required this.imdb,
    required this.release,
    required this.genres,
    required this.casts,
    required this.countries,
    required this.productions,
    required this.years,
    required this.seasons,
    required this.related,
  });

  MovieItem toItem() => MovieItem(
        name: name,
        thumbnail: thumbnail,
        link: link,
        type: type,
        quality: quality,
        info: release.length >= 4 ? release.substring(0, 4) : release,
      );
}

/// One of the streaming servers offered on a watch page.
class ServerOption {
  final String name;
  final String embedUrl;
  const ServerOption(this.name, this.embedUrl);

  @override
  bool operator ==(Object other) => other is ServerOption && other.embedUrl == embedUrl;

  @override
  int get hashCode => embedUrl.hashCode;
}

class SubtitleInfo {
  final String url;
  final String label;
  final String language;
  const SubtitleInfo(this.url, this.label, this.language);

  @override
  bool operator ==(Object other) => other is SubtitleInfo && other.url == url;

  @override
  int get hashCode => url.hashCode;
}

/// What the home page offers: carousel slides + titled rows.
class HomeContent {
  final List<FeaturedItem> featured;
  final List<(String, List<MovieItem>)> sections;
  const HomeContent({required this.featured, required this.sections});
}
