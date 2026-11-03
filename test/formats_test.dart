import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:seitify/net/formats.dart';
import 'package:seitify/net/youtube.dart';

const _audio = [
  MediaFormat(id: '139', ext: 'm4a', videoCodec: 'none', audioCodec: 'mp4a.40.5', kbps: 48.8, size: 1650000, url: 'u'),
  MediaFormat(id: '249', ext: 'webm', videoCodec: 'none', audioCodec: 'opus', kbps: 48.7, size: 1640000, url: 'u'),
  MediaFormat(id: '250', ext: 'webm', videoCodec: 'none', audioCodec: 'opus', kbps: 63.8, size: 2150000, url: 'u'),
  MediaFormat(id: '140', ext: 'm4a', videoCodec: 'none', audioCodec: 'mp4a.40.2', kbps: 129.4, size: 4370000, url: 'u'),
  MediaFormat(id: '251', ext: 'webm', videoCodec: 'none', audioCodec: 'opus', kbps: 126.4, size: 4270000, url: 'u'),
];

const _video = [
  MediaFormat(id: '160', ext: 'mp4', videoCodec: 'avc1.4D400C', audioCodec: 'none', height: 144, kbps: 103, size: 3490000),
  MediaFormat(id: '136', ext: 'mp4', videoCodec: 'avc1.4D401F', audioCodec: 'none', height: 720, kbps: 1062, size: 35900000),
  MediaFormat(id: '398', ext: 'mp4', videoCodec: 'av01.0.05M.0', audioCodec: 'none', height: 720, kbps: 861, size: 29100000),
  MediaFormat(id: '137', ext: 'mp4', videoCodec: 'avc1.640028', audioCodec: 'none', height: 1080, kbps: 3279, size: 110000000),
  MediaFormat(id: '247', ext: 'webm', videoCodec: 'vp9', audioCodec: 'none', height: 720, kbps: 1000, size: 33800000),
  MediaFormat(id: '313', ext: 'webm', videoCodec: 'vp9', audioCodec: 'none', height: 2160, kbps: 9000, size: 300000000),
];

const _length = Duration(minutes: 4, seconds: 30);

Map<String, dynamic> _playerResponse({List<Map<String, dynamic>>? streams, bool live = false}) => {
      'playabilityStatus': {'status': 'OK'},
      'videoDetails': {
        'title': 'Daft Punk - One More Time (Official Video)',
        'author': 'Daft Punk - Topic',
        'lengthSeconds': '320',
        'isLive': live,
      },
      'streamingData': {
        'adaptiveFormats': streams ??
            [
              {
                'itag': 251,
                'url': 'https://a/251',
                'mimeType': 'audio/webm; codecs="opus"',
                'averageBitrate': 126000,
                'contentLength': '4000000',
              },
              {
                'itag': 137,
                'url': 'https://a/137',
                'mimeType': 'video/mp4; codecs="avc1.640028"',
                'averageBitrate': 3200000,
                'contentLength': '110000000',
                'height': 1080,
              },
            ],
      },
    };

void main() {
  group('youtubeIdOf', () {
    test('finds the id in every kind of YouTube link', () {
      for (final url in [
        'https://www.youtube.com/watch?v=dQw4w9WgXcQ',
        'https://youtube.com/watch?t=3&v=dQw4w9WgXcQ&list=PL1',
        'https://m.youtube.com/watch?v=dQw4w9WgXcQ',
        'https://music.youtube.com/watch?v=dQw4w9WgXcQ',
        'https://youtu.be/dQw4w9WgXcQ?si=abc',
        'https://www.youtube.com/shorts/dQw4w9WgXcQ',
        'https://www.youtube.com/embed/dQw4w9WgXcQ',
        'https://www.youtube.com/live/dQw4w9WgXcQ',
      ]) {
        expect(youtubeIdOf(url), 'dQw4w9WgXcQ', reason: url);
      }
    });

    test('leaves other sites and whole playlists to yt-dlp', () {
      expect(youtubeIdOf('https://www.youtube.com/playlist?list=PL123'), isNull);
      expect(youtubeIdOf('https://vimeo.com/76979871'), isNull);
      expect(youtubeIdOf('https://example.com/watch?v=dQw4w9WgXcQ'), isNull);
      expect(youtubeIdOf('not a link'), isNull);
    });
  });

  group('pickAudioStream', () {
    test('never picks more data than the quality allows', () {
      expect(pickAudioStream(_audio, 'saver').kbps, lessThanOrEqualTo(56));
      expect(pickAudioStream(_audio, 'normal').id, '140');
      expect(pickAudioStream(_audio, 'high').id, '140');
    });

    test('never picks a stream with video in it', () {
      final picked = pickAudioStream(
        [
          ..._audio,
          const MediaFormat(id: '18', ext: 'mp4', videoCodec: 'avc1', audioCodec: 'mp4a', kbps: 500, url: 'u'),
        ],
        'high',
      );
      expect(picked.hasVideo, isFalse);
    });

    test('takes the lowest stream when even that is over the limit', () {
      const only = [MediaFormat(id: '1', ext: 'm4a', videoCodec: 'none', audioCodec: 'aac', kbps: 192, url: 'u')];
      expect(pickAudioStream(only, 'saver').id, '1');
    });
  });

  group('saveFormats', () {
    test('a normal YouTube video offers every format it really has', () {
      final saves = saveFormats([..._audio, ..._video], _length);
      expect(saves.map((f) => f.name), ['MP3', 'M4A', 'OPUS', 'MP4', 'WEBM']);
    });

    test('MP4 lists the real heights, best first, and hides tiny ones', () {
      final mp4 = saveFormats([..._audio, ..._video], _length).firstWhere((f) => f.name == 'MP4');
      expect(mp4.options.map((o) => o.label), ['1080p', '720p']);
      expect(mp4.note, isEmpty);
    });

    test('video sizes include the sound that gets merged in', () {
      final mp4 = saveFormats([..._audio, ..._video], _length).firstWhere((f) => f.name == 'MP4');
      expect(mp4.options.last.size, 35900000 + 4370000);
    });

    test('a height only WEBM reaches is offered as WEBM, with its sound', () {
      final webm = saveFormats([..._audio, ..._video], _length).firstWhere((f) => f.name == 'WEBM');
      expect(webm.options.first.label, '2160p');
      expect(webm.options.first.spec.selector, '313+bestaudio[ext=webm]/313+bestaudio');
    });

    test('Opus gets rewrapped so it is saved as audio, not as a webm video', () {
      final opus = saveFormats(_audio, _length).firstWhere((f) => f.name == 'OPUS');
      expect(opus.options.first.spec.convert, 'opus');
    });

    test('audio-only link offers no video', () {
      final saves = saveFormats(_audio, _length);
      expect(saves.where((f) => f.isVideo), isEmpty);
    });

    test('a video with no sound offers no audio format', () {
      final saves = saveFormats(_video, _length);
      expect(saves.where((f) => !f.isVideo), isEmpty);
    });

    test('a direct link with no codec details still counts as video and sound', () {
      const direct = [MediaFormat(id: 'mp4', ext: 'mp4', size: 5000000)];
      expect(saveFormats(direct, _length).map((f) => f.name), ['MP3', 'MP4']);
    });

    test('a direct mp3 link is audio only', () {
      const direct = [MediaFormat(id: 'mp3', ext: 'mp3', size: 5000000)];
      expect(saveFormats(direct, _length).map((f) => f.name), ['MP3']);
    });

    test('a site with no MP4 warns that converting takes longer', () {
      const ogv = [MediaFormat(id: '1', ext: 'ogv', height: 480, kbps: 800)];
      final saves = saveFormats(ogv, _length);
      expect(saves.firstWhere((f) => f.name == 'MP4').note, isNotEmpty);
      expect(saves.map((f) => f.name), contains('OGV'));
    });

    test('falls back to small videos when that is all there is', () {
      const small = [MediaFormat(id: '1', ext: 'mp4', height: 240, kbps: 200)];
      final mp4 = saveFormats(small, _length).firstWhere((f) => f.name == 'MP4');
      expect(mp4.options.map((o) => o.label), ['240p']);
    });

    test('estimates a size from the bitrate when the site gives none', () {
      const hls = [MediaFormat(id: '1', ext: 'mp4', height: 720, kbps: 1000, direct: false)];
      final mp4 = saveFormats(hls, const Duration(seconds: 80)).firstWhere((f) => f.name == 'MP4');
      expect(mp4.options.single.size, 10000000);
    });
  });

  group('LinkInfo', () {
    test('says why a link cannot be saved', () {
      expect(const LinkInfo(url: 'u', title: 't', live: true).blocked, contains('live'));
      expect(const LinkInfo(url: 'u', title: 't', protected: true).blocked, contains('DRM'));
      expect(const LinkInfo(url: 'u', title: 't').blocked, contains('No video'));
      expect(const LinkInfo(url: 'u', title: 't').saves, isEmpty);
    });

    test('tells audio-only and silent links apart', () {
      expect(const LinkInfo(url: 'u', title: 't', formats: _audio).verdict, contains('Audio only'));
      expect(const LinkInfo(url: 'u', title: 't', formats: _video).verdict, contains('no sound'));
      expect(
        const LinkInfo(url: 'u', title: 't', formats: [..._audio, ..._video]).verdict,
        contains('audio or video'),
      );
    });

    test('playlists are offered as a whole, and endless mixes are not', () {
      const list = LinkInfo(url: 'https://youtube.com/playlist?list=PL1', title: 't', count: 12);
      expect(list.blocked, isNull);
      expect(list.saves.map((f) => f.name), ['MP3', 'MP4']);
      const single = LinkInfo(url: 'https://youtube.com/watch?v=a&list=PL1', title: 't');
      expect(single.inPlaylist, isTrue);
      const mix = LinkInfo(url: 'https://youtube.com/watch?v=a&list=RDabc', title: 't');
      expect(mix.inPlaylist, isFalse);
    });
  });

  test('a link read by the generic reader is named after its website', () {
    expect(siteName('Generic', 'https://www.w3schools.com/html/mov_bbb.mp4'), 'w3schools.com');
    expect(siteName('Youtube', 'https://youtu.be/x'), 'Youtube');
  });

  test('formatSize stays readable', () {
    expect(formatSize(640000), '640 KB');
    expect(formatSize(4200000), '4.2 MB');
    expect(formatSize(40400000), '40 MB');
    expect(formatSize(1500000000), '1.5 GB');
  });

  group('YouTubeDirect', () {
    test('reads streams and skips dubbed and volume-limited copies', () {
      final info = YouTubeDirect.parse(
        'abcdefghijk',
        _playerResponse(streams: [
          {'itag': 251, 'url': 'https://a', 'mimeType': 'audio/webm; codecs="opus"', 'averageBitrate': 126000},
          {
            'itag': 140,
            'url': 'https://b',
            'mimeType': 'audio/mp4; codecs="mp4a.40.2"',
            'audioTrack': {'audioIsDefault': false},
          },
          {'itag': 141, 'url': 'https://c', 'mimeType': 'audio/mp4; codecs="mp4a.40.2"', 'isDrc': true},
          {'itag': 139, 'mimeType': 'audio/mp4; codecs="mp4a.40.5"', 'signatureCipher': 'x'},
        ]),
      );
      expect(info.formats.map((f) => f.id), ['251']);
      expect(info.formats.single.isOpus, isTrue);
      expect(info.artist, 'Daft Punk');
      expect(info.duration, const Duration(seconds: 320));
    });

    test('a video without direct streams is left to yt-dlp', () {
      expect(() => YouTubeDirect.parse('abcdefghijk', _playerResponse(streams: [])), throwsStateError);
    });

    test('writes details yt-dlp can load, with the clean title for the file tags', () {
      final info = YouTubeDirect.parse('abcdefghijk', _playerResponse());
      final json = jsonDecode(YouTubeDirect.ytDlpInfo(info)) as Map<String, dynamic>;
      expect(json['title'], 'One More Time');
      expect(json['artist'], 'Daft Punk');
      expect(json['extractor_key'], 'Youtube');
      final formats = (json['formats'] as List).cast<Map<String, dynamic>>();
      expect(formats.first['ext'], 'webm');
      expect(formats.first['vcodec'], 'none');
      expect(formats.last['acodec'], 'none');
      expect(formats.last['height'], 1080);
      expect(formats.first['http_headers'], {'User-Agent': YouTubeDirect.agent});
    });

    MockClient fakeYouTube(List<String> statuses, List<String> visitors) {
      var visits = 0;
      return MockClient((request) async {
        if (request.url.path == '/sw.js_data') {
          return http.Response('[[["${visitors[visits++]}"]]]', 200);
        }
        final status = statuses.removeAt(0);
        return http.Response(jsonEncode({..._playerResponse(), 'playabilityStatus': {'status': status}}), 200);
      });
    }

    test('sends the visitor id with the request and keeps it for the next one', () async {
      var seen = '';
      var visits = 0;
      final client = MockClient((request) async {
        if (request.url.path == '/sw.js_data') {
          visits++;
          return http.Response('[[["CgtYVkp6dVFMeDFxbyj07JLXBjIKCg"]]]', 200);
        }
        seen = request.headers['X-Goog-Visitor-Id'] ?? '';
        return http.Response(jsonEncode(_playerResponse()), 200);
      });
      final direct = YouTubeDirect(client: client);
      await direct.video('abcdefghijk');
      await direct.video('abcdefghijk');
      expect(seen, 'CgtYVkp6dVFMeDFxbyj07JLXBjIKCg');
      expect(visits, 1);
    });

    test('one dropped connection is retried instead of giving up on the fast route', () async {
      var dropped = false;
      final client = MockClient((request) async {
        if (!dropped) {
          dropped = true;
          throw http.ClientException('Connection reset by peer');
        }
        if (request.url.path == '/sw.js_data') {
          return http.Response('[[["CgtYVkp6dVFMeDFxbyj07JLXBjIKCg"]]]', 200);
        }
        return http.Response(jsonEncode(_playerResponse()), 200);
      });
      expect((await YouTubeDirect(client: client).video('abcdefghijk')).title, contains('One More Time'));
    });

    test('a stale visitor id is replaced once', () async {
      final direct = YouTubeDirect(
        client: fakeYouTube(
          ['OK', 'LOGIN_REQUIRED', 'OK'],
          ['CgtYVkp6dVFMeDFxbyj07JLXBjIKCg', 'CgtNZXdWaXNpdG9ySWRIZXJlMTIz'],
        ),
      );
      await direct.video('abcdefghijk');
      expect((await direct.video('abcdefghijk')).title, contains('One More Time'));
    });

    test('a refusal on a fresh visitor id fails, so the caller can use yt-dlp', () {
      final direct = YouTubeDirect(
        client: fakeYouTube(['LOGIN_REQUIRED'], ['CgtYVkp6dVFMeDFxbyj07JLXBjIKCg']),
      );
      expect(direct.video('abcdefghijk'), throwsStateError);
    });

    test('a page with no visitor id fails instead of asking YouTube anyway', () {
      final client = MockClient((_) async => http.Response('nothing useful', 200));
      expect(YouTubeDirect(client: client).video('abcdefghijk'), throwsStateError);
    });
  });
}
