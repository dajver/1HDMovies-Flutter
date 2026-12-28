import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:one_hd_movies/data/repositories/cloud_sync_repository.dart';
import 'package:one_hd_movies/data/repositories/notifications_repository.dart';
import 'package:one_hd_movies/data/sync/sync_collection.dart';
import 'package:one_hd_movies/domain/models.dart';
import 'package:one_hd_movies/domain/notifications.dart';
import 'package:one_hd_movies/data/sync/synced_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Counts writes (Windows shared_preferences rewrites its whole file on each).
class _CountingPrefs extends Fake implements SharedPreferences {
  final values = <String, String>{};
  int writes = 0;

  @override
  String? getString(String key) => values[key];

  @override
  Future<bool> setString(String key, String value) async {
    writes++;
    values[key] = value;
    return true;
  }
}

/// The sync rules must match the native apps exactly (soft deletes +
/// last-writer-wins per key), or devices resurrect each other's deletions.
void main() {
  const uid = 'user1';
  late FakeFirebaseFirestore db;
  late CloudSyncRepository sync;
  late SyncedStore favorites;
  late SyncedStore progress;

  final t1 = DateTime(2026, 1, 1);
  final t2 = DateTime(2026, 1, 2);
  final t3 = DateTime(2026, 1, 3);
  const a = 'https://1hd.one/movie/a/';
  const b = 'https://1hd.one/movie/b/';

  CollectionReference<Map<String, dynamic>> col(SyncCollection c) =>
      db.collection('users').doc(uid).collection(c.path);

  Future<List<Map<String, dynamic>>> docs(SyncCollection c) async =>
      (await col(c).get()).docs.map((d) => d.data()).toList();

  Map<String, dynamic> cloudFavorite(String link, DateTime at, {bool deleted = false}) => {
        'linkToDetails': link,
        'name': 'Cloud $link',
        'type': 'Movie',
        'watchMovieLinkWithEpisodeId': link, // field only the native apps use
        'addedAt': Timestamp.fromDate(at),
        'updatedAt': Timestamp.fromDate(at),
        'deleted': deleted,
      };

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    db = FakeFirebaseFirestore();
    sync = CloudSyncRepository(uid: () => uid, firestore: () => db);
    favorites = SyncedStore(prefs, 'favorites');
    progress = SyncedStore(prefs, 'playbackProgress');
  });

  test('signed out: no-op', () async {
    final out = CloudSyncRepository(uid: () => null, firestore: () => db);
    expect(await out.syncAll({SyncCollection.favorites: favorites}), isFalse);
  });

  test('local-only record is uploaded in the native document shape', () async {
    await favorites.put(SyncedRecord(a, t1, {'name': 'A', 'type': 'Movie'}));
    await sync.reconcile(SyncCollection.favorites, favorites, uid);

    final doc = (await docs(SyncCollection.favorites)).single;
    expect(doc['linkToDetails'], a);
    expect(doc['name'], 'A');
    expect(doc['deleted'], false);
    expect((doc['addedAt'] as Timestamp).toDate(), t1);
    expect((doc['updatedAt'] as Timestamp).toDate(), t1);
  });

  test('cloud-only active record is downloaded, keeping fields the app does not use', () async {
    await col(SyncCollection.favorites).add(cloudFavorite(a, t1));
    await sync.reconcile(SyncCollection.favorites, favorites, uid);

    final r = favorites[a]!;
    expect(r.date, t1);
    expect(r.data['watchMovieLinkWithEpisodeId'], a);
    expect(r.data.containsKey('addedAt'), isFalse, reason: 'the date is stored separately');
  });

  test('a newer cloud deletion removes the local copy (no resurrection)', () async {
    await favorites.put(SyncedRecord(a, t1, {'name': 'A'}));
    await col(SyncCollection.favorites).add(cloudFavorite(a, t2, deleted: true));

    await sync.reconcile(SyncCollection.favorites, favorites, uid);

    expect(favorites.contains(a), isFalse);
    expect((await docs(SyncCollection.favorites)).single['deleted'], true);
  });

  test('a local deletion soft-deletes the cloud doc instead of removing it', () async {
    await col(SyncCollection.favorites).add(cloudFavorite(a, t1));
    await favorites.delete(a, t2);

    await sync.reconcile(SyncCollection.favorites, favorites, uid);

    final doc = (await docs(SyncCollection.favorites)).single;
    expect(doc['deleted'], true);
    expect((doc['updatedAt'] as Timestamp).toDate(), t2);
    expect(favorites.tombstones, isEmpty, reason: 'tombstone dropped once the cloud has it');
    expect(favorites.contains(a), isFalse);
  });

  test('re-adding after a deletion re-activates the cloud doc', () async {
    await col(SyncCollection.favorites).add(cloudFavorite(a, t1, deleted: true));
    await favorites.put(SyncedRecord(a, t2, {'name': 'A again'}));

    await sync.reconcile(SyncCollection.favorites, favorites, uid);

    final doc = (await docs(SyncCollection.favorites)).single;
    expect(doc['deleted'], false);
    expect(doc['name'], 'A again');
  });

  test('an older local deletion loses to a newer cloud re-add', () async {
    await favorites.delete(a, t1);
    await col(SyncCollection.favorites).add(cloudFavorite(a, t2));

    await sync.reconcile(SyncCollection.favorites, favorites, uid);

    expect(favorites.contains(a), isTrue);
    expect((await docs(SyncCollection.favorites)).single['deleted'], false);
  });

  test('deleting something the cloud never had leaves a cloud tombstone', () async {
    await favorites.delete(b, t1);
    await sync.reconcile(SyncCollection.favorites, favorites, uid);
    final doc = (await docs(SyncCollection.favorites)).single;
    expect(doc, containsPair('linkToDetails', b));
    expect(doc['deleted'], true);
  });

  test('duplicate docs for one key: newest kept, the rest deleted', () async {
    await col(SyncCollection.favorites).add(cloudFavorite(a, t1));
    await col(SyncCollection.favorites).add(cloudFavorite(a, t3));
    await col(SyncCollection.favorites).add(cloudFavorite(a, t2));

    await sync.reconcile(SyncCollection.favorites, favorites, uid);

    final remaining = await docs(SyncCollection.favorites);
    expect(remaining, hasLength(1));
    expect((remaining.single['updatedAt'] as Timestamp).toDate(), t3);
    expect(favorites[a]!.date, t3);
  });

  test('legacy docs without updatedAt use their legacy date field', () async {
    await col(SyncCollection.watchedEpisodes).add({'episodeLink': a, 'watchedAt': Timestamp.fromDate(t2)});
    final prefs = await SharedPreferences.getInstance();
    final watched = SyncedStore(prefs, 'watchedEpisodes');
    await sync.reconcile(SyncCollection.watchedEpisodes, watched, uid);
    expect(watched[a]!.date, t2);
  });

  group('playback progress merges content, newest wins', () {
    Map<String, dynamic> cloudProgress(double pos, DateTime at) =>
        {'contentLink': a, 'position': pos, 'duration': 6000.0, 'updatedAt': Timestamp.fromDate(at), 'deleted': false};

    test('newer cloud position is applied locally', () async {
      await progress.put(SyncedRecord(a, t1, {'position': 100.0, 'duration': 6000.0}));
      await col(SyncCollection.playbackProgress).add(cloudProgress(900, t2));
      await sync.reconcile(SyncCollection.playbackProgress, progress, uid);
      expect(progress[a]!.data['position'], 900);
    });

    test('newer local position overwrites the cloud', () async {
      await progress.put(SyncedRecord(a, t3, {'position': 1200.0, 'duration': 6000.0}));
      await col(SyncCollection.playbackProgress).add(cloudProgress(900, t2));
      await sync.reconcile(SyncCollection.playbackProgress, progress, uid);
      expect((await docs(SyncCollection.playbackProgress)).single['position'], 1200);
    });
  });

  group('live single-record writes', () {
    test('upsert does not overwrite a newer cloud doc', () async {
      await col(SyncCollection.favorites).add(cloudFavorite(a, t3));
      sync.upsert(SyncCollection.favorites, SyncedRecord(a, t1, {'name': 'stale'}));
      await sync.drain();
      expect((await docs(SyncCollection.favorites)).single['name'], 'Cloud $a');
    });

    test('writes for one key land in order (upsert then delete)', () async {
      sync.upsert(SyncCollection.playbackProgress, SyncedRecord(a, t1, {'position': 50.0}));
      sync.softDelete(SyncCollection.playbackProgress, a, t2);
      await sync.drain();
      final d = (await docs(SyncCollection.playbackProgress)).single;
      expect(d['deleted'], true);
    });
  });

  // Episode snapshots & notifications: never deleted; newest date wins.
  group('snapshots & notifications', () {
    late NotificationsRepository repo;
    setUp(() async {
      repo = NotificationsRepository(await SharedPreferences.getInstance(), sync);
    });

    test('newer cloud snapshot replaces the local one; older is overwritten by local', () async {
      await repo.applyRemoteSnapshot(EpisodeSnapshot(a, ['e1'], t1));
      await db.collection('users').doc(uid).collection('episodeSnapshots').add({
        'linkToDetails': a, 'knownEpisodeLinks': ['e1', 'e2'], 'lastCheckedAt': Timestamp.fromDate(t2),
      });
      await sync.syncNotifications(repo);
      expect(repo.snapshot(a)!.knownEpisodeLinks, ['e1', 'e2']);

      await repo.applyRemoteSnapshot(EpisodeSnapshot(a, ['e1', 'e2', 'e3'], t3));
      await sync.syncNotifications(repo);
      final cloud = (await db.collection('users').doc(uid).collection('episodeSnapshots').get()).docs.single.data();
      expect(cloud['knownEpisodeLinks'], ['e1', 'e2', 'e3']);
    });

    test('a "read" on the same batch propagates both ways; a newer batch wins outright', () async {
      final batch = ShowNotification(
        showLink: a, showName: 'A', showThumbnail: '', newEpisodeCount: 2,
        latestEpisodeNumber: 'Episode 2', latestEpisodeName: '', detectedAt: t2, isRead: false,
      );
      await repo.applyRemoteNotification(batch);
      await sync.syncNotifications(repo); // uploads it
      final col = db.collection('users').doc(uid).collection('showNotifications');
      await (await col.get()).docs.single.reference.update({'isRead': true}); // read on another device

      await sync.syncNotifications(repo);
      expect(repo.notification(a)!.isRead, isTrue);

      await repo.addNewEpisodes(
        showLink: a, showName: 'A', showThumbnail: '', at: t3,
        newEpisodes: const [Episode(number: 'Episode 3', name: '', link: 'e3')],
      );
      await sync.drain();
      final doc = (await col.get()).docs.single.data();
      expect(doc['isRead'], false);
      expect(doc['newEpisodeCount'], 1, reason: 'count restarts after it was read');
      expect(doc['latestEpisodeNumber'], 'Episode 3');
    });
  });

  test('a sync pass writes the local store once, not once per record (Windows freeze)', () async {
    for (var i = 0; i < 200; i++) {
      await col(SyncCollection.favorites).add(cloudFavorite('https://1hd.one/movie/m$i/', t1));
    }
    final prefs = _CountingPrefs();
    final store = SyncedStore(prefs, 'favorites');
    await sync.reconcile(SyncCollection.favorites, store, uid);

    expect(store.records, hasLength(200));
    expect(prefs.writes, lessThanOrEqualTo(2), reason: 'records + tombstones, once');
    final reloaded = SyncedStore(prefs, 'favorites');
    expect(reloaded.records, hasLength(200), reason: 'the batched write persisted everything');

    await sync.reconcile(SyncCollection.favorites, store, uid);
    expect(prefs.writes, lessThanOrEqualTo(2), reason: 'nothing changed → nothing rewritten');
  });
}
