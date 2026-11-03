import 'dart:convert';

import 'package:http/http.dart' as http;

import '../model/track.dart';
import 'formats.dart';

/// Asks YouTube for a video's streams without starting python, in about half a second.
///
/// This uses the visionOS client, which yt-dlp also uses when it has no JavaScript runtime.
/// Its links need no signature solving, and they work at once, while the web and TV clients'
/// links return 403 for as long as the pre-roll ad would have lasted. YouTube refuses it
/// without a visitor id, so one is fetched first. Anything unexpected throws, and the caller
/// falls back to yt-dlp, which is kept up to date and can follow YouTube's changes.
class YouTubeDirect {
  YouTubeDirect({http.Client? client}) : _http = client ?? http.Client();

  static const agent = 'Mozilla/5.0 (Macintosh; Intel Mac OS X 15_7_3) AppleWebKit/605.1.15 '
      '(KHTML, like Gecko) Version/26.0 Safari/605.1.15';
  static const _version = '1.02';
  static const _clientId = '101';
  static const _limit = Duration(seconds: 6);
  static const _chunkBytes = 10485760;

  static final _visitorPattern = RegExp(r'"(Cg[\w\-%=]{20,})"');
  static final _mimePattern = RegExp(r'^(audio|video)/(\w+); codecs="([^"]+)"');

  final http.Client _http;
  String? _visitor;

  Future<LinkInfo> video(String id) async {
    final fresh = _visitor == null;
    final body = await _player(id);
    if (_isOk(body)) return parse(id, body);
    // A visitor id can go stale during a long session, so a new one gets one try.
    if (!fresh) {
      _visitor = null;
      final retry = await _player(id);
      if (_isOk(retry)) return parse(id, retry);
    }
    throw StateError('YouTube said ${body['playabilityStatus']?['status']}');
  }

  bool _isOk(Map<String, dynamic> body) => body['playabilityStatus']?['status'] == 'OK';

  Future<String> _visitorId() async {
    final known = _visitor;
    if (known != null) return known;
    final response = await _retrying(
      () => _http.get(Uri.parse('https://www.youtube.com/sw.js_data'), headers: {'User-Agent': agent}),
    );
    final id = _visitorPattern.firstMatch(response.body)?.group(1);
    if (id == null) throw StateError('No visitor id');
    return _visitor = id;
  }

  Future<Map<String, dynamic>> _player(String id) async {
    final visitor = await _visitorId();
    final response = await _retrying(
      () => _http.post(
        Uri.parse('https://www.youtube.com/youtubei/v1/player?prettyPrint=false'),
        headers: {
          'Content-Type': 'application/json',
          'User-Agent': agent,
          'Origin': 'https://www.youtube.com',
          'X-YouTube-Client-Name': _clientId,
          'X-YouTube-Client-Version': _version,
          'X-Goog-Visitor-Id': visitor,
        },
        body: jsonEncode({
          'context': {
            'client': {
              'clientName': 'VISIONOS',
              'clientVersion': _version,
              'deviceMake': 'Apple',
              'deviceModel': 'RealityDevice17,1',
              'userAgent': agent,
              'osName': 'visionOS',
              'osVersion': '26.5.23O471',
              'hl': 'en',
              'timeZone': 'UTC',
              'utcOffsetMinutes': 0,
              'visitorData': visitor,
            },
          },
          'videoId': id,
          'contentCheckOk': true,
          'racyCheckOk': true,
        }),
      ),
    );
    return jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
  }

  /// Connections get reset now and then, and a second try is still far faster than yt-dlp.
  Future<http.Response> _retrying(Future<http.Response> Function() send) async {
    try {
      return await send().timeout(_limit);
    } on http.ClientException {
      return send().timeout(_limit);
    }
  }

  /// Turns the player response into a [LinkInfo]. Public so tests can feed it saved responses.
  static LinkInfo parse(String id, Map<String, dynamic> body) {
    final details = body['videoDetails'] as Map<String, dynamic>;
    final streams = (body['streamingData']?['adaptiveFormats'] as List?) ?? const [];
    final formats = [
      for (final s in streams.cast<Map<String, dynamic>>()) ?_format(s),
    ];
    // Live videos come as an HLS manifest instead, which only yt-dlp reads.
    if (formats.isEmpty && details['isLive'] != true) throw StateError('No direct streams');
    return LinkInfo(
      url: 'https://www.youtube.com/watch?v=$id',
      videoId: id,
      title: details['title'] as String,
      artist: (details['author'] as String).replaceFirst(RegExp(r' - Topic$'), ''),
      duration: Duration(seconds: int.parse(details['lengthSeconds'] as String)),
      thumbnail: 'https://i.ytimg.com/vi/$id/hqdefault.jpg',
      site: 'YouTube',
      live: details['isLive'] == true,
      formats: formats,
    );
  }

  static MediaFormat? _format(Map<String, dynamic> s) {
    final url = s['url'] as String?;
    final match = _mimePattern.firstMatch(s['mimeType'] as String);
    // Dubbed tracks and volume-limited copies would otherwise be picked by bitrate.
    final dubbed = s['audioTrack']?['audioIsDefault'] == false;
    if (url == null || match == null || dubbed || s['isDrc'] == true) return null;
    final audio = match[1] == 'audio';
    final bitrate = (s['averageBitrate'] ?? s['bitrate'] ?? 0) as num;
    return MediaFormat(
      id: '${s['itag']}',
      url: url,
      ext: audio && match[2] == 'mp4' ? 'm4a' : match[2]!,
      videoCodec: audio ? 'none' : match[3]!,
      audioCodec: audio ? match[3]! : 'none',
      height: (s['height'] as num?)?.toInt() ?? 0,
      width: (s['width'] as num?)?.toInt() ?? 0,
      fps: (s['fps'] as num?)?.toInt() ?? 0,
      kbps: bitrate / 1000,
      size: int.tryParse(s['contentLength'] as String? ?? '') ?? 0,
      initRange: _range(s['initRange']),
      indexRange: _range(s['indexRange']),
    );
  }

  static String _range(Object? value) {
    if (value is! Map) return '';
    final start = value['start'];
    final end = value['end'];
    return start == null || end == null ? '' : '$start-$end';
  }

  /// The same details in the shape `yt-dlp --load-info-json` reads, so a download can start
  /// straight away instead of reading the video a second time.
  static String ytDlpInfo(LinkInfo info) {
    final (title, artist) = splitVideoTitle(info.title, info.artist);
    return jsonEncode({
      '_type': 'video',
      'id': info.videoId,
      'title': title,
      'artist': artist,
      'uploader': info.artist,
      'duration': info.duration.inSeconds,
      'thumbnail': info.thumbnail,
      'webpage_url': info.url,
      'extractor': 'youtube',
      'extractor_key': 'Youtube',
      'formats': [
        for (final f in info.formats)
          {
            'format_id': f.id,
            'url': f.url,
            'ext': f.ext,
            'protocol': 'https',
            'vcodec': f.videoCodec,
            'acodec': f.audioCodec,
            'tbr': f.kbps,
            'filesize': f.size == 0 ? null : f.size,
            if (f.height > 0) 'height': f.height,
            'http_headers': {'User-Agent': agent},
            'downloader_options': {'http_chunk_size': _chunkBytes},
          },
      ],
    });
  }
}
