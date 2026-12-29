/// The Firestore collections shared with the native iOS / Android apps
/// (`users/{uid}/<name>`). Must stay identical to iOS `SyncCollection`.
enum SyncCollection {
  favorites('favorites', keyField: 'linkToDetails', legacyDateField: 'addedAt'),

  /// Show-level "watched" (a whole show is done; it lives in the Watched screen).
  watched('watched', keyField: 'linkToDetails', legacyDateField: 'watchedAt'),
  watchedEpisodes('watchedEpisodes', keyField: 'episodeLink', legacyDateField: 'watchedAt'),
  playbackProgress('playbackProgress', keyField: 'contentLink', legacyDateField: 'updatedAt');

  const SyncCollection(this.path, {required this.keyField, required this.legacyDateField});

  final String path;

  /// The doc field holding the record's identity (a site URL).
  final String keyField;

  /// Older docs have no `updatedAt`; their date lives here.
  final String legacyDateField;
}
