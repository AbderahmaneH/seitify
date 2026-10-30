import 'dart:convert';

import 'package:http/http.dart' as http;

import '../model/track.dart';

class LyricLine {
  const LyricLine(this.time, this.text);

  /// Null for plain lyrics that have no timing.
  final Duration? time;
  final String text;
}

final _stamp = RegExp(r'^\[(\d+):(\d+)(?:\.(\d+))?\]\s?(.*)$');

/// Parses LRC lines such as `[01:12.34] words`.
List<LyricLine> parseLrc(String text) {
  final lines = <LyricLine>[];
  for (final raw in const LineSplitter().convert(text)) {
    final m = _stamp.firstMatch(raw.trim());
    if (m == null) continue;
    final fraction = (m[3] ?? '0').padRight(3, '0').substring(0, 3);
    lines.add(LyricLine(
      Duration(minutes: int.parse(m[1]!), seconds: int.parse(m[2]!), milliseconds: int.parse(fraction)),
      m[4]!,
    ));
  }
  return lines;
}

/// Looks lyrics up on LRCLIB, a free lyrics service with no key or ads.
Future<List<LyricLine>> fetchLyrics(Track track) async {
  final params = {
    'track_name': track.title,
    if (track.artist != Track.unknownArtist) 'artist_name': track.artist,
    if (track.duration > Duration.zero) 'duration': '${track.duration.inSeconds}',
  };
  final headers = {'User-Agent': 'Seitify (personal music player)'};
  var body = await _get(Uri.https('lrclib.net', '/api/get', params), headers);
  if (body == null) {
    final found = await _get(
      Uri.https('lrclib.net', '/api/search', {'q': '${track.title} ${track.artist}'}),
      headers,
    );
    final list = found as List?;
    if (list != null && list.isNotEmpty) body = list.first;
  }
  if (body is! Map) return [];
  final synced = body['syncedLyrics'] as String?;
  if (synced != null && synced.isNotEmpty) return parseLrc(synced);
  final plain = body['plainLyrics'] as String?;
  if (plain == null) return [];
  return const LineSplitter().convert(plain).map((l) => LyricLine(null, l)).toList();
}

Future<Object?> _get(Uri uri, Map<String, String> headers) async {
  final response = await http.get(uri, headers: headers).timeout(const Duration(seconds: 10));
  return response.statusCode == 200 ? jsonDecode(response.body) : null;
}
