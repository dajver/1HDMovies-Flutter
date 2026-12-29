enum SyncCollection {
  favorites('favorites', keyField: 'linkToDetails', legacyDateField: 'addedAt'),

  watched('watched', keyField: 'linkToDetails', legacyDateField: 'watchedAt'),
  watchedEpisodes('watchedEpisodes', keyField: 'episodeLink', legacyDateField: 'watchedAt'),
  playbackProgress('playbackProgress', keyField: 'contentLink', legacyDateField: 'updatedAt');

  const SyncCollection(this.path, {required this.keyField, required this.legacyDateField});

  final String path;

  final String keyField;

  final String legacyDateField;
}
