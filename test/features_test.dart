import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:seitify/model/store.dart';
import 'package:seitify/model/track.dart';
import 'package:seitify/net/dash.dart';
import 'package:seitify/net/formats.dart';

const _video720 = MediaFormat(
  id: '136',
  ext: 'mp4',
  videoCodec: 'avc1.4D401F',
  audioCodec: 'none',
  height: 720,
  width: 1280,
  fps: 30,
  kbps: 1062,
  url: 'https://r1.googlevideo.com/videoplayback?itag=136&mime=video%2Fmp4&sig=a&b=c',
  initRange: '0-738',
  indexRange: '739-1382',
);
const _video1080 = MediaFormat(
  id: '137',
  ext: 'mp4',
  videoCodec: 'avc1.640028',
  audioCodec: 'none',
  height: 1080,
  width: 1920,
  kbps: 3279,
  url: 'https://r1.googlevideo.com/videoplayback?itag=137',
  initRange: '0-740',
  indexRange: '741-1500',
);
const _av1 = MediaFormat(
  id: '398',
  ext: 'mp4',
  videoCodec: 'av01.0.05M.08',
  audioCodec: 'none',
  height: 720,
  width: 1280,
  kbps: 861,
  url: 'https://r1.googlevideo.com/videoplayback?itag=398',
  initRange: '0-700',
  indexRange: '701-1300',
);
const _audio = MediaFormat(
  id: '140',
  ext: 'm4a',
  videoCodec: 'none',
  audioCodec: 'mp4a.40.2',
  kbps: 129,
  url: 'https://r1.googlevideo.com/videoplayback?itag=140',
  initRange: '0-631',
  indexRange: '632-1050',
);

LinkInfo _info(List<MediaFormat> formats) => LinkInfo(
      url: 'https://youtu.be/abcdefghijk',
      title: 'A video',
      duration: const Duration(minutes: 3, seconds: 7),
      formats: formats,
    );

void main() {
  group('dashManifest', () {
    test('describes picture and sound with their byte ranges, ready for the player', () {
      final mpd = dashManifest(_info([_video720, _audio]), maxHeight: 720);
      expect(mpd, contains('mediaPresentationDuration="PT187S"'));
      expect(mpd, contains('<AdaptationSet mimeType="video/mp4"'));
      expect(mpd, contains('<AdaptationSet mimeType="audio/mp4"'));
      expect(mpd, contains('codecs="avc1.4D401F" bandwidth="1062000" width="1280" height="720" frameRate="30"'));
      expect(mpd, contains('<SegmentBase indexRange="739-1382"><Initialization range="0-738"/></SegmentBase>'));
    });

    test('escapes the ampersands in stream addresses, or the XML would be broken', () {
      final mpd = dashManifest(_info([_video720, _audio]), maxHeight: 720);
      expect(mpd, contains('itag=136&amp;mime=video%2Fmp4&amp;sig=a&amp;b=c'));
      expect(mpd, isNot(contains('&sig')));
    });

    test('keeps to the chosen quality and prefers H.264, which every phone plays', () {
      final mpd = dashManifest(_info([_video720, _video1080, _av1, _audio]), maxHeight: 720);
      expect(mpd, contains('id="136"'));
      expect(mpd, isNot(contains('id="137"')));
      expect(mpd, isNot(contains('id="398"')));
    });

    test('offers every allowed size, smallest first, so the player can adapt to the connection', () {
      final mpd = dashManifest(_info([_video1080, _video720, _audio]), maxHeight: 1080);
      expect(mpd.indexOf('id="136"'), lessThan(mpd.indexOf('id="137"')));
    });

    test('refuses streams without an index, so the caller falls back to yt-dlp', () {
      const bare = MediaFormat(id: '136', ext: 'mp4', videoCodec: 'avc1', audioCodec: 'none', height: 720, url: 'u');
      expect(() => dashManifest(_info([bare, _audio]), maxHeight: 720), throwsStateError);
      expect(() => dashManifest(_info([_video720]), maxHeight: 720), throwsStateError);
    });
  });

  group('greetingFor', () {
    test('follows the time of day with the name', () {
      expect(greetingFor(DateTime(2026, 1, 1, 3), name: 'Seita'), 'Up late, Seita');
      expect(greetingFor(DateTime(2026, 1, 1, 9), name: 'Seita'), 'Good morning, Seita');
      expect(greetingFor(DateTime(2026, 1, 1, 14), name: 'Seita'), 'Good afternoon, Seita');
      expect(greetingFor(DateTime(2026, 1, 1, 21), name: 'Seita'), 'Good evening, Seita');
    });

    test('works without a name', () {
      expect(greetingFor(DateTime(2026, 1, 1, 9), name: '  '), 'Good morning');
    });

    test('uses your own words when you set them', () {
      expect(greetingFor(DateTime(2026, 1, 1, 9), name: 'Seita', custom: ' Turn it up '), 'Turn it up');
    });
  });

  group('Store', () {
    late Directory dir;
    late Store store;

    setUp(() async {
      TestWidgetsFlutterBinding.ensureInitialized();
      dir = await Directory.systemTemp.createTemp('seitify_store');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        (_) async => dir.path,
      );
      store = Store();
      await store.load();
    });

    const song = Track(id: 'yt:abc', uri: 'https://youtu.be/abc', title: 'Song', artist: 'Artist');
    const other = Track(id: 'yt:def', uri: 'https://youtu.be/def', title: 'Other', artist: 'Artist');

    test('a backup brings likes, playlists and settings back on a fresh install', () async {
      store
        ..toggleLike(song)
        ..update((s) {
          s.name = 'Seita';
          s.accent = 'sage';
          s.boost = true;
        });
      store.addToPlaylist(store.createPlaylist('Drive'), other);
      final backup = store.exportBackup(DateTime(2026, 11, 3));

      final fresh = Store();
      await fresh.load();
      fresh.liked.clear();
      fresh.playlists.clear();
      fresh.update((s) => s.accent = 'apricot');
      final result = fresh.restoreBackup(backup);
      expect(result.liked, 1);
      expect(result.playlists, 1);
      expect(fresh.liked, [song]);
      expect(fresh.playlists.single.tracks, [other]);
      expect(fresh.accent, 'sage');
      expect(fresh.boost, isTrue);
    });

    test('restoring twice adds nothing twice', () {
      store.toggleLike(song);
      final backup = store.exportBackup(DateTime(2026, 11, 3));
      expect(store.restoreBackup(backup).liked, 0);
      expect(store.liked.length, 1);
    });

    test('a file that is not a backup is refused and changes nothing', () {
      expect(() => store.restoreBackup('{"hello": 1}'), throwsFormatException);
      expect(() => store.restoreBackup('not json at all'), throwsFormatException);
      expect(store.liked, isEmpty);
    });

    test('a backup leaves out the queue, which belongs to one phone', () {
      store.saveSession([song], 0, Duration.zero);
      final data = jsonDecode(store.exportBackup(DateTime(2026, 11, 3))) as Map<String, dynamic>;
      expect(data.containsKey('queue'), isFalse);
      expect(data['kind'], Store.backupKind);
    });

    test('search history keeps the newest first, without repeats or links', () {
      store
        ..addSearch('daft punk')
        ..addSearch('Kavinsky')
        ..addSearch('DAFT PUNK')
        ..addSearch('https://youtu.be/abc')
        ..addSearch('   ');
      expect(store.searches, ['DAFT PUNK', 'Kavinsky']);
    });

    test('search history can be switched off', () {
      store.update((s) => s.keepSearches = false);
      store.addSearch('anything');
      expect(store.searches, isEmpty);
    });

    tearDown(() async {
      // Lets the delayed save finish before the folder goes away.
      await Future<void>.delayed(const Duration(milliseconds: 700));
      await dir.delete(recursive: true);
    });
  });
}
