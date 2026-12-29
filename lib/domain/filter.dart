/// Catalogue filters for All Movies / All TV Shows (the site's `/filter` page).
/// Port of iOS `FilterOptions` / `FilterData`.
enum FilterSort {
  defaultSort('default', 'Default'),
  lastUpdated('last_updated', 'Last Updated');

  const FilterSort(this.value, this.label);
  final String value;
  final String label;
}

class FilterOptions {
  final String genre;
  final String country;
  final String year;
  final FilterSort sort;

  const FilterOptions({this.genre = '', this.country = '', this.year = '', this.sort = FilterSort.defaultSort});

  /// Nothing chosen → show the plain catalogue instead of `/filter`.
  bool get isEmpty => genre.isEmpty && country.isEmpty && year.isEmpty && sort == FilterSort.defaultSort;

  FilterOptions copyWith({String? genre, String? country, String? year, FilterSort? sort}) => FilterOptions(
    genre: genre ?? this.genre,
    country: country ?? this.country,
    year: year ?? this.year,
    sort: sort ?? this.sort,
  );

  /// `type` is "2" for movies, "1" for TV series (site values).
  Map<String, String> query({required bool movies}) => {
    'type': movies ? '2' : '1',
    if (genre.isNotEmpty) 'genre': genre,
    if (country.isNotEmpty) 'country': country,
    if (year.isNotEmpty) 'year': year,
    'sort': sort.value,
  };

  @override
  bool operator ==(Object other) =>
      other is FilterOptions &&
      other.genre == genre &&
      other.country == country &&
      other.year == year &&
      other.sort == sort;

  @override
  int get hashCode => Object.hash(genre, country, year, sort);
}

abstract final class FilterData {
  static const genres = [
    'Drama',
    'Comedy',
    'Thriller',
    'Action',
    'Romance',
    'Horror',
    'Crime',
    'Documentary',
    'Adventure',
    'Mystery',
    'Fantasy',
    'Family',
    'Science Fiction',
    'TV Movie',
    'Animation',
    'History',
    'Music',
    'War',
    'Western',
  ];

  static const countries = [
    'United States of America',
    'United Kingdom',
    'France',
    'Canada',
    'Germany',
    'Japan',
    'Italy',
    'India',
    'Spain',
    'Australia',
    'Hong Kong',
    'South Korea',
    'China',
    'Belgium',
    'Sweden',
    'Mexico',
    'Denmark',
    'Ireland',
    'Poland',
    'Russia',
    'Netherlands',
    'Brazil',
    'Norway',
    'Argentina',
    'South Africa',
    'Finland',
    'Switzerland',
    'New Zealand',
    'Austria',
    'Thailand',
    'Turkey',
    'Hungary',
    'Czech Republic',
    'Taiwan',
    'Israel',
    'Romania',
    'Philippines',
    'Portugal',
    'Greece',
    'Chile',
    'Indonesia',
    'Iceland',
    'Colombia',
    'Ukraine',
    'Singapore',
    'Serbia',
    'Nigeria',
    'Malaysia',
    'Iran',
  ];

  /// Current year down to 1970 (iOS hard-codes its start year; this doesn't go stale).
  static List<String> get years => [for (var y = DateTime.now().year; y >= 1970; y--) '$y'];
}
