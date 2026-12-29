import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:one_hd_movies/core/site_domain.dart';
import 'package:one_hd_movies/data/repositories/cloud_sync_repository.dart';
import 'package:one_hd_movies/data/sync/link_migration.dart';
import 'package:one_hd_movies/data/sync/synced_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await SiteDomain.init();
    SiteDomain.debugReset();
  });
  tearDown(() {
    SiteDomain.probeHost = (_) async => null;
    SiteDomain.debugReset();
  });

  group('resolver', () {
    test('adopts the most preferred live host', () async {
      SiteDomain.probeHost = (h) async => (h == '1hd.cc' || h == '1hd.watch') ? h : null;
      expect(await SiteDomain.rediscover(), isTrue);
      expect(SiteDomain.host, '1hd.cc');
    });

    test('stops waiting once the top-ranked host answers', () async {
      final never = Completer<String?>();
      SiteDomain.probeHost = (h) => h == '1hd.one' ? Future.value(h) : never.future;
      expect(await SiteDomain.rediscover().timeout(const Duration(seconds: 1)), isTrue);
      expect(SiteDomain.host, '1hd.one');
    });

    test('a redirect teaches a brand-new host, which then ranks first', () async {
      SiteDomain.debugReset(host: '1hd.art');
      SiteDomain.probeHost = (h) async => h == '1hd.one' ? '1hd.newtld' : null;
      await SiteDomain.rediscover();
      expect(SiteDomain.host, '1hd.newtld');
      expect(SiteDomain.knownHosts, contains('1hd.newtld'));
      expect(SiteDomain.preferenceOrder.first, '1hd.newtld');
      expect(SiteDomain.live('https://1hd.art/movie/x/'), 'https://1hd.newtld/movie/x/');
    });

    test('returns from a fallback mirror to the preferred host, at most every 6 h', () async {
      SiteDomain.debugReset(host: '1hd.watch');
      var probes = 0;
      SiteDomain.probeHost = (h) async {
        probes++;
        return h == '1hd.one' ? h : null;
      };
      expect(await SiteDomain.returnToPreferredIfNeeded(), isTrue);
      expect(SiteDomain.host, '1hd.one');

      SiteDomain.debugReset(host: '1hd.watch');
      probes = 0;
      expect(await SiteDomain.returnToPreferredIfNeeded(), isFalse, reason: 'throttled for 6 h');
      expect(probes, 0);
    });

    test('free on the preferred host', () async {
      var probes = 0;
      SiteDomain.probeHost = (h) async {
        probes++;
        return h;
      };
      expect(await SiteDomain.returnToPreferredIfNeeded(), isFalse);
      expect(probes, 0);
    });
  });

  group('link migration', () {
    test('local: re-keys records, tombstones and episode links; a newer live-host copy wins', () async {
      final prefs = await SharedPreferences.getInstance();
      final store = SyncedStore(prefs, 'favorites');
      await store.put(
        SyncedRecord('https://1hd.art/series/a/', DateTime(2026), {
          'seasonsList': [
            {
              'episodes': [
                {'link': 'https://1hd.art/series/a/1-1/'},
              ],
            },
          ],
        }),
      );
      await store.put(SyncedRecord('https://1hd.art/movie/b/', DateTime(2025), {'name': 'old copy'}));
      await store.put(SyncedRecord('https://1hd.one/movie/b/', DateTime(2026), {'name': 'saved after the move'}));
      await store.delete('https://1hd.art/movie/c/', DateTime(2026));

      expect(await store.rekey(SiteDomain.live, rewriteData: LinkMigration.migrateFavoriteData), isTrue);

      expect(store.records.keys.toSet(), {'https://1hd.one/series/a/', 'https://1hd.one/movie/b/'});
      expect(store['https://1hd.one/movie/b/']!.data['name'], 'saved after the move');
      final ep = ((store['https://1hd.one/series/a/']!.data['seasonsList'] as List).single as Map)['episodes'] as List;
      expect((ep.single as Map)['link'], 'https://1hd.one/series/a/1-1/');
      expect(store.tombstones.keys, ['https://1hd.one/movie/c/']);
      expect(await store.rekey(SiteDomain.live), isFalse, reason: 'idempotent');
    });

    test('cloud: fields updated in place; old-host doc dropped when a live-host doc exists', () async {
      final db = FakeFirebaseFirestore();
      final sync = CloudSyncRepository(uid: () => 'u', firestore: () => db);
      final col = db.collection('users').doc('u').collection('watchedEpisodes');
      final ts = Timestamp.fromDate(DateTime(2026));
      await col.add({'episodeLink': 'https://1hd.art/series/a/1-1/', 'watchedAt': ts});
      await col.add({'episodeLink': 'https://1hd.art/series/a/1-2/', 'watchedAt': ts});
      await col.add({'episodeLink': 'https://1hd.one/series/a/1-2/', 'watchedAt': ts});

      await sync.migrateStoredLinks();

      final links = (await col.get()).docs.map((d) => d.data()['episodeLink']).toList()..sort();
      expect(links, ['https://1hd.one/series/a/1-1/', 'https://1hd.one/series/a/1-2/']);
    });
  });
}
