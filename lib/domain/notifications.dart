/// Episode links known for a favorited show at the last check — new episodes
/// are the ones missing from here (iOS `ShowEpisodeSnapshot`).
class EpisodeSnapshot {
  final String showLink;
  final List<String> knownEpisodeLinks;
  final DateTime lastCheckedAt;
  const EpisodeSnapshot(this.showLink, this.knownEpisodeLinks, this.lastCheckedAt);

  Map<String, Object> toJson() =>
      {'link': showLink, 'known': knownEpisodeLinks, 'checked': lastCheckedAt.millisecondsSinceEpoch};

  factory EpisodeSnapshot.fromJson(Map<String, dynamic> j) => EpisodeSnapshot(
        j['link'] as String,
        List<String>.from(j['known'] as List? ?? const []),
        DateTime.fromMillisecondsSinceEpoch(j['checked'] as int? ?? 0),
      );
}

/// One "new episodes" notification per favorited show (iOS `ShowNotification`).
class ShowNotification {
  final String showLink;
  final String showName;
  final String showThumbnail;

  /// New episodes since the user last read it.
  final int newEpisodeCount;
  final String latestEpisodeNumber;
  final String latestEpisodeName;
  final DateTime detectedAt;
  final bool isRead;

  const ShowNotification({
    required this.showLink,
    required this.showName,
    required this.showThumbnail,
    required this.newEpisodeCount,
    required this.latestEpisodeNumber,
    required this.latestEpisodeName,
    required this.detectedAt,
    required this.isRead,
  });

  ShowNotification copyWith({bool? isRead}) => ShowNotification(
        showLink: showLink,
        showName: showName,
        showThumbnail: showThumbnail,
        newEpisodeCount: newEpisodeCount,
        latestEpisodeNumber: latestEpisodeNumber,
        latestEpisodeName: latestEpisodeName,
        detectedAt: detectedAt,
        isRead: isRead ?? this.isRead,
      );

  Map<String, Object> toJson() => {
        'link': showLink,
        'name': showName,
        'thumbnail': showThumbnail,
        'count': newEpisodeCount,
        'latestNumber': latestEpisodeNumber,
        'latestName': latestEpisodeName,
        'detected': detectedAt.millisecondsSinceEpoch,
        'read': isRead,
      };

  factory ShowNotification.fromJson(Map<String, dynamic> j) => ShowNotification(
        showLink: j['link'] as String,
        showName: j['name'] as String? ?? '',
        showThumbnail: j['thumbnail'] as String? ?? '',
        newEpisodeCount: j['count'] as int? ?? 0,
        latestEpisodeNumber: j['latestNumber'] as String? ?? '',
        latestEpisodeName: j['latestName'] as String? ?? '',
        detectedAt: DateTime.fromMillisecondsSinceEpoch(j['detected'] as int? ?? 0),
        isRead: j['read'] as bool? ?? false,
      );
}
