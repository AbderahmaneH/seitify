// Drives the real screens and gestures, so a layout overflow or a broken animation fails here.
// To review the design, set SEITIFY_SHOTS to a folder and run with --update-goldens, and every
// screen is written there as a PNG in both themes.
import 'dart:async';
import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:provider/provider.dart';
import 'package:seitify/audio/handler.dart';
import 'package:seitify/main.dart';
import 'package:seitify/model/library.dart';
import 'package:seitify/model/store.dart';
import 'package:seitify/model/track.dart';
import 'package:seitify/net/downloads.dart';
import 'package:seitify/net/formats.dart';
import 'package:seitify/net/online.dart';
import 'package:seitify/ui/link_sheet.dart';
import 'package:seitify/ui/now_playing.dart';
import 'package:seitify/ui/settings_screen.dart';
import 'package:seitify/ui/theme.dart';
import 'package:seitify/ui/video_screen.dart';
import 'package:seitify/ui/widgets.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

final _shots = Platform.environment['SEITIFY_SHOTS'];

const _phone = Size(1080, 2340);
const _phoneRatio = 2.77;
const _smallPhone = Size(720, 1280);
const _smallRatio = 2.0;

Track _song(int i, String title, String artist, String album, int seconds) => Track(
      id: 'audio:$i',
      uri: 'content://media/$i',
      title: title,
      artist: artist,
      album: album,
      duration: Duration(seconds: seconds),
      added: 100 - i,
      folder: 'Music',
    );

final _songs = [
  _song(1, 'Midnight City', 'M83', "Hurry Up, We're Dreaming", 243),
  _song(2, 'Redbone', 'Childish Gambino', 'Awaken, My Love!', 327),
  _song(3, 'Dreams', 'Fleetwood Mac', 'Rumours', 257),
  _song(4, 'Nights', 'Frank Ocean', 'Blonde', 307),
  _song(5, 'Tadow', 'Masego & FKJ', 'Lady Lady', 301),
  _song(6, 'A very long song title that will never fit on one line of any phone', 'Frank Ocean', 'Blonde', 184),
  _song(7, 'Electric Feel', 'MGMT', 'Oracular Spectacular', 229),
  _song(8, 'Sunset Lover', 'Petit Biscuit', 'Presence', 238),
];

const _formats = [
  MediaFormat(id: '140', ext: 'm4a', videoCodec: 'none', audioCodec: 'mp4a.40.2', kbps: 129, size: 4300000),
  MediaFormat(id: '251', ext: 'webm', videoCodec: 'none', audioCodec: 'opus', kbps: 126, size: 4200000),
  MediaFormat(id: '137', ext: 'mp4', videoCodec: 'avc1.640028', audioCodec: 'none', height: 1080, kbps: 3279, size: 110000000),
  MediaFormat(id: '136', ext: 'mp4', videoCodec: 'avc1.4D401F', audioCodec: 'none', height: 720, kbps: 1062, size: 35900000),
  MediaFormat(id: '313', ext: 'webm', videoCodec: 'vp9', audioCodec: 'none', height: 2160, kbps: 9000, size: 300000000),
];

class _FakeOnline extends Online {
  _FakeOnline(super.store);

  @override
  Future<VideoSource> watch(Track track, {Map<String, String> access = const {}}) async =>
      VideoSource(Uri.parse('https://example.com/video.mp4'));

  @override
  Future<LinkInfo> inspect(String url, {Map<String, String> access = const {}}) async => const LinkInfo(
        url: 'https://youtu.be/x',
        title: 'Fleetwood Mac - Dreams (Official Music Video)',
        artist: 'Fleetwood Mac',
        duration: Duration(seconds: 257),
        site: 'YouTube',
        formats: _formats,
      );
}

/// Stands in for the Android video player, reporting a 16:9 video that is ready to play.
class _FakeVideoPlayer extends VideoPlayerPlatform with MockPlatformInterfaceMixin {
  // One plain stream per player, which holds the ready event until the controller listens.
  final _events = <int, StreamController<VideoEvent>>{};
  final played = <int>[];
  int _next = 0;

  @override
  Future<void> init() async {}

  @override
  Future<int?> createWithOptions(VideoCreationOptions options) async {
    final id = ++_next;
    _events[id] = StreamController<VideoEvent>()
      ..add(VideoEvent(
        eventType: VideoEventType.initialized,
        duration: const Duration(minutes: 3, seconds: 20),
        size: const Size(1280, 720),
      ));
    return id;
  }

  @override
  Stream<VideoEvent> videoEventsFor(int playerId) => _events[playerId]!.stream;

  @override
  Future<void> play(int playerId) async => played.add(playerId);

  @override
  Future<void> pause(int playerId) async {}

  @override
  Future<void> setVolume(int playerId, double volume) async {}

  @override
  Future<void> setLooping(int playerId, bool looping) async {}

  @override
  Future<void> setPlaybackSpeed(int playerId, double speed) async {}

  @override
  Future<void> seekTo(int playerId, Duration position) async {}

  @override
  Future<Duration> getPosition(int playerId) async => const Duration(seconds: 42);

  @override
  Future<void> setMixWithOthers(bool mixWithOthers) async {}

  @override
  Future<void> dispose(int playerId) async {}

  @override
  Widget buildViewWithOptions(VideoViewOptions options) => const ColoredBox(color: Color(0xFF35506A));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final videoPlayer = _FakeVideoPlayer();
  VideoPlayerPlatform.instance = videoPlayer;
  late Store store;
  late Library library;
  late Downloads downloads;
  late _FakeOnline online;
  late SeitifyHandler handler;

  setUpAll(() async {
    Future<void> load(String family, List<String> files) async {
      final loader = FontLoader(family);
      for (final f in files) {
        loader.addFont(rootBundle.load(f));
      }
      await loader.load();
    }

    await load('Figtree', [
      for (final w in ['Regular', 'Medium', 'SemiBold', 'Bold']) 'assets/fonts/Figtree-$w.ttf'
    ]);
    await load('Bricolage', [
      for (final w in ['SemiBold', 'Bold', 'ExtraBold']) 'assets/fonts/Bricolage-$w.ttf'
    ]);
    await load('MaterialIcons', ['fonts/MaterialIcons-Regular.otf']);

    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final temp = await Directory.systemTemp.createTemp('seitify_test');
    messenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (_) async => temp.path,
    );
    messenger.setMockMethodCallHandler(const MethodChannel('seitify/native'), (call) async {
      return switch (call.method) {
        'hasMediaPermission' || 'isOnline' => true,
        'scanLibrary' => [
            for (final s in _songs)
              {
                'id': s.id,
                'uri': s.uri,
                'title': s.title,
                'artist': s.artist,
                'album': s.album,
                'duration': s.duration.inMilliseconds,
                'folder': s.folder,
                'added': s.added,
                'albumId': 1,
                'isVideo': false,
              },
          ],
        _ => null,
      };
    });
    messenger.setMockMethodCallHandler(const MethodChannel('com.ryanheise.audio_session'), (_) async => null);
    messenger.setMockMethodCallHandler(const MethodChannel('com.ryanheise.android_audio_manager'), (_) async => null);
    messenger.setMockStreamHandler(
      const EventChannel('seitify/downloads'),
      MockStreamHandler.inline(onListen: (_, sink) => sink.success(<Object>[])),
    );
    addTearDown(() => MiniPlayerSlot.builder = null);
  });

  Future<void> prepare(WidgetTester tester, {bool playing = false, bool empty = false}) async {
    store = Store();
    await tester.runAsync(store.load);
    library = Library(() => 30)
      ..permission = true
      ..songs = empty ? [] : _songs
      ..videos = empty ? [] : [_songs[0]];
    downloads = Downloads(library);
    online = _FakeOnline(store);
    handler = SeitifyHandler(store, online);
    if (empty) return;
    store.history.addAll(_songs.reversed.take(6));
    store.liked.addAll(_songs.take(3));
    store.playlists.add(Playlist(id: '1', name: 'Late drive', tracks: [_songs[3], _songs[0], _songs[2]]));
    store.playlists.add(Playlist(id: '2', name: 'Morning', tracks: [_songs[2]]));
    handler.current.value = _songs[1];
    handler.tracks.value = _songs;
    if (playing) {
      handler.playbackState.add(PlaybackState(
        playing: true,
        processingState: AudioProcessingState.ready,
      ));
    }
  }

  Widget providers(Widget child) => MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: store),
          ChangeNotifierProvider.value(value: library),
          ChangeNotifierProvider.value(value: downloads),
          Provider<Online>.value(value: online),
          Provider<SeitifyHandler>.value(value: handler),
        ],
        child: child,
      );

  void screen(WidgetTester tester, {Size size = _phone, double ratio = _phoneRatio}) {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = ratio;
    tester.view.padding = const FakeViewPadding(top: 90, bottom: 40);
    addTearDown(tester.view.reset);
  }

  /// Screens with looping animations never settle, so time is stepped by hand.
  Future<void> advance(WidgetTester tester, [int steps = 8]) async {
    for (var i = 0; i < steps; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
      await tester.pump(const Duration(milliseconds: 150));
    }
  }

  /// Library timers outlive the screens: the image cache tidies up after ten seconds, and reading
  /// a cover's colours gives up after five.
  Future<void> finish(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 11));
  }

  Future<void> shot(WidgetTester tester, String name) async {
    final folder = _shots;
    if (folder == null) return;
    final theme = store.theme;
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('$folder/${name}_$theme.png'));
  }

  Future<void> openApp(WidgetTester tester, String theme) async {
    store.theme = theme;
    await tester.pumpWidget(providers(const SeitifyApp()));
    await advance(tester, 12);
  }

  Finder tab(String label) => find.text(label).last;

  Future<void> openSettings(WidgetTester tester) async {
    await tester.tap(find.byIcon(Icons.settings_rounded));
    await advance(tester, 8);
  }

  for (final theme in const ['dark', 'light']) {
    group('$theme theme', () {
      testWidgets('every settings page opens and reviews well', (tester) async {
        screen(tester);
        await prepare(tester, playing: true);
        await openApp(tester, theme);
        await openSettings(tester);
        await shot(tester, 'settings_hub');
        for (final (page, name) in const [
          ('Appearance', 'appearance'),
          ('Playback', 'playback'),
          ('Streaming and data', 'streaming'),
          ('Downloads', 'settings_downloads'),
          ('Library and search', 'library_settings'),
          ('Home screen widgets', 'widgets'),
          ('Backup', 'backup'),
          ('About', 'about'),
        ]) {
          await tester.scrollUntilVisible(find.text(page), 200, scrollable: find.byType(Scrollable).last);
          await tester.tap(find.text(page));
          await advance(tester, 8);
          await shot(tester, name);
          await tester.pageBack();
          await advance(tester, 6);
        }
        await finish(tester);
      });

      testWidgets('the video player opens, hides its controls and hands over to audio', (tester) async {
        screen(tester);
        await prepare(tester, playing: true);
        await openApp(tester, theme);
        final context = tester.element(find.byType(Scaffold).first);
        VideoScreen.open(context, Track.youtube(
          videoId: 'abcdefghijk',
          title: 'A video with a long title that has to scroll across',
          artist: 'Someone',
          duration: const Duration(minutes: 3, seconds: 20),
        ));
        await advance(tester, 8);
        expect(find.byType(VideoScreen), findsOneWidget);
        expect(videoPlayer.played, isNotEmpty);
        await shot(tester, 'video');
        await tester.tap(find.byType(VideoScreen));
        await advance(tester, 4);
        await tester.tap(find.byIcon(Icons.more_vert_rounded).last);
        await advance(tester, 6);
        await shot(tester, 'video_menu');
        await tester.tap(find.text('Keep listening as audio'));
        await advance(tester, 8);
        expect(find.byType(VideoScreen), findsNothing);
        await finish(tester);
      });

      testWidgets('every tab lays out and reviews well', (tester) async {
        screen(tester);
        await prepare(tester, playing: true);
        await openApp(tester, theme);
        await shot(tester, 'home');
        await tester.tap(tab('Search'));
        await advance(tester);
        await shot(tester, 'search');
        await tester.tap(tab('Library'));
        await advance(tester);
        await shot(tester, 'library');
        await tester.tap(find.text('Albums'));
        await advance(tester);
        await shot(tester, 'albums');
        await tester.tap(tab('Downloads'));
        await advance(tester);
        await shot(tester, 'downloads');
        await finish(tester);
      });

      testWidgets('the empty home screen', (tester) async {
        screen(tester);
        await prepare(tester, empty: true);
        await openApp(tester, theme);
        await shot(tester, 'empty');
        await finish(tester);
      });

      testWidgets('the player opens from the mini player, and closes by dragging', (tester) async {
        screen(tester);
        await prepare(tester, playing: true);
        await openApp(tester, theme);
        await tester.tap(find.byType(MiniPlayer));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 140));
        await shot(tester, 'player_opening');
        await advance(tester, 10);
        expect(find.byType(NowPlayingScreen), findsOneWidget);
        await shot(tester, 'player');

        // A small pull springs back.
        await tester.drag(find.byType(NowPlayingScreen), const Offset(0, 90), warnIfMissed: false);
        await advance(tester, 6);
        expect(find.byType(NowPlayingScreen), findsOneWidget);

        // A long pull closes it.
        final gesture = await tester.startGesture(const Offset(200, 300));
        await gesture.moveBy(const Offset(0, 40));
        await tester.pump();
        await gesture.moveBy(const Offset(0, 180));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 16));
        await shot(tester, 'player_dragging');
        await gesture.moveBy(const Offset(0, 220));
        await tester.pump();
        await gesture.up();
        await advance(tester, 8);
        expect(find.byType(NowPlayingScreen), findsNothing);
        await finish(tester);
      });

      testWidgets('swiping the sleeve changes the song, and the like burst plays', (tester) async {
        screen(tester);
        await prepare(tester, playing: true);
        await openApp(tester, theme);
        await tester.tap(find.byType(MiniPlayer));
        await advance(tester, 10);
        await tester.drag(find.byType(NowPlayingScreen), const Offset(-240, 0), warnIfMissed: false);
        await advance(tester, 6);
        await tester.tap(find.byIcon(Icons.favorite_rounded).evaluate().isEmpty
            ? find.byIcon(Icons.favorite_border_rounded)
            : find.byIcon(Icons.favorite_rounded));
        await tester.pump(const Duration(milliseconds: 120));
        await shot(tester, 'player_like');
        await advance(tester, 6);
        await finish(tester);
      });

      testWidgets('the link sheet shows formats and switches between them', (tester) async {
        screen(tester);
        await prepare(tester, playing: true);
        await openApp(tester, theme);
        final context = tester.element(find.byType(Scaffold).first);
        showLinkSheet(context, 'https://youtu.be/x');
        await advance(tester, 6);
        await tester.tap(find.text('MP4'));
        await advance(tester, 6);
        expect(find.textContaining('Save MP4'), findsOneWidget);
        await shot(tester, 'link');
        await finish(tester);
      });

      testWidgets('settings, an album and the track menu', (tester) async {
        screen(tester);
        await prepare(tester, playing: true);
        await openApp(tester, theme);
        final context = tester.element(find.byType(Scaffold).first);
        Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const SettingsScreen()));
        await advance(tester, 8);
        await shot(tester, 'settings');
        Navigator.of(context).pop();
        await advance(tester, 6);
        Navigator.of(context).push(MaterialPageRoute<void>(
          builder: (_) => TrackListScreen(title: 'Blonde', tracks: _songs.sublist(3, 6)),
        ));
        await advance(tester, 8);
        await shot(tester, 'album');
        Navigator.of(context).pop();
        await advance(tester, 6);
        showTrackMenu(context, _songs[3]);
        await advance(tester, 6);
        await shot(tester, 'menu');
        await finish(tester);
      });
    });
  }

  testWidgets('the greeting is yours to change, from Home', (tester) async {
    screen(tester);
    await prepare(tester, playing: true);
    await openApp(tester, 'dark');
    await tester.tap(find.textContaining('Seita').first);
    await advance(tester, 6);
    await tester.enterText(find.byType(TextField).first, 'Abderrahmane');
    await tester.tap(find.text('Welcome back'));
    await advance(tester, 4);
    await shot(tester, 'greeting');
    await tester.tap(find.text('Save'));
    await advance(tester, 6);
    expect(find.text('Welcome back, Abderrahmane'), findsOneWidget);
    expect(store.name, 'Abderrahmane');
    await finish(tester);
  });

  testWidgets('recent searches come back as chips', (tester) async {
    screen(tester);
    await prepare(tester, playing: true);
    store.searches.addAll(['daft punk', 'lofi beats']);
    await openApp(tester, 'dark');
    await tester.tap(tab('Search'));
    await advance(tester, 6);
    expect(find.text('daft punk'), findsOneWidget);
    await shot(tester, 'search_recent');
    await finish(tester);
  });

  testWidgets('an accent change recolours the app', (tester) async {
    screen(tester);
    await prepare(tester, playing: true);
    await openApp(tester, 'dark');
    store.update((s) => s.accent = 'sky');
    await advance(tester, 6);
    final palette = Theme.of(tester.element(find.byType(Scaffold).first)).extension<Palette>()!;
    expect(palette.accent, accentFor('sky').dark);
    await finish(tester);
  });

  testWidgets('switching theme cross-fades without losing your place', (tester) async {
    screen(tester);
    await prepare(tester, playing: true);
    await openApp(tester, 'dark');
    await tester.tap(tab('Library'));
    await advance(tester);
    store.update((s) => s.theme = 'light');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    await advance(tester, 6);
    expect(find.text('Library'), findsWidgets);
    expect(Theme.of(tester.element(find.byType(Scaffold).first)).brightness, Brightness.light);
    await finish(tester);
  });

  testWidgets('a small phone with large text still fits', (tester) async {
    screen(tester, size: _smallPhone, ratio: _smallRatio);
    await prepare(tester, playing: true);
    await tester.pumpWidget(MediaQuery(
      data: const MediaQueryData(textScaler: TextScaler.linear(1.3)),
      child: providers(const SeitifyApp()),
    ));
    await advance(tester, 12);
    await tester.tap(find.byType(MiniPlayer));
    await advance(tester, 10);
    expect(find.byType(NowPlayingScreen), findsOneWidget);
    await finish(tester);
  });
}
