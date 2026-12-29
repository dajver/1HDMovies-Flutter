import 'models.dart';

enum ListingKind { movies, tvShows, tag }

class ListingSource {
  final String title;
  final ListingKind kind;

  final String url;

  const ListingSource._(this.title, this.kind, [this.url = '']);

  static const movies = ListingSource._('All Movies', ListingKind.movies);
  static const tvShows = ListingSource._('All TV Shows', ListingKind.tvShows);

  factory ListingSource.tag(TagRef tag) => ListingSource._(tag.name, ListingKind.tag, tag.url);

  @override
  bool operator ==(Object other) =>
      other is ListingSource && other.kind == kind && other.url == url && other.title == title;

  @override
  int get hashCode => Object.hash(kind, url, title);
}

const dashboardGenres = [
  TagRef('Action', '/genre/action'),
  TagRef('Comedy', '/genre/comedy'),
  TagRef('Drama', '/genre/drama'),
  TagRef('Fantasy', '/genre/fantasy'),
  TagRef('Horror', '/genre/horror'),
  TagRef('Mystery', '/genre/mystery'),
  TagRef('Animation', '/genre/animation'),
  TagRef('Top IMDB', '/top-imdb'),
];
