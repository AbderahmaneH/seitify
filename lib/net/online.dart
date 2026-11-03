import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

import '../model/store.dart';
import '../model/track.dart';
import '../native.dart';
import 'dash.dart';
import 'formats.dart';
import 'youtube.dart';

/// What the video player is handed. [kind] is `dash` or `hls` for streams, or `progressive` for
/// a plain file or a file on the phone.
class VideoSource {
  const VideoSource(this.uri, {this.kind = 'progressive', this.headers = const {}});

  final Uri uri;
  final String kind;
  final Map<String, String> headers;
}

class ResolvedStream {
  const ResolvedStream(this.url, this.headers, this.expires, this.label);

  final String url;
  final Map<String, String> headers;
  final DateTime expires;

  /// For example `OPUS · 50 kbps`.
  final String label;

  bool get isFresh => DateTime.now().isBefore(expires);
}

/// Search, stream lookup and link checks. YouTube is asked directly wherever possible, because
/// starting python takes seconds. yt-dlp handles every other site and anything that fails here.
class Online {
  Online(this.store);

  static const _searchLimit = Duration(seconds: 10);
  static const _lookupLimit = Duration(seconds: 60);
  static const _probeLimit = Duration(seconds: 90);

  final Store store;
  final _yt = YoutubeExplode();
  final _direct = YouTubeDirect();
  final _streams = <String, ResolvedStream>{};
  final _pending = <String, Future<ResolvedStream>>{};
  final _directFailed = <String>{};

  Future<List<Track>> search(String query) async {
    try {
      final results =
          await _yt.search.search(query, filter: TypeFilters.video).timeout(_searchLimit);
      return results
          .where((v) => !v.isLive)
          .map((v) {
            final (title, artist) = splitVideoTitle(v.title, v.author);
            return Track.youtube(
              videoId: v.id.value,
              title: title,
              artist: artist,
              duration: v.duration ?? Duration.zero,
            );
          })
          .toList();
    } on Object catch (e) {
      debugPrint('Fast search failed, using yt-dlp: $e');
      await _requireInternet();
      return (await Native.search(query, 20).timeout(_lookupLimit)).map(_fromEntry).toList();
    }
  }

  /// A queue of songs similar to [seed], starting with it.
  Future<List<Track>> radio(Track seed) async {
    final related = (await Native.radio(seed.videoId)).map(_fromEntry).toList();
    return [seed, ...related.where((t) => t != seed)];
  }

  Track _fromEntry(Map<String, dynamic> e) {
    final (title, artist) = splitVideoTitle(e['title'] as String, e['artist'] as String);
    return Track.youtube(
      videoId: e['id'] as String,
      title: title,
      artist: artist,
      duration: Duration(seconds: (e['duration'] as num).toInt()),
      // Live streams have no hqdefault.jpg, so the guessed address would be blank.
      thumbnail: (e['thumbnail'] as String).isEmpty ? null : e['thumbnail'] as String,
    );
  }

  /// Works out what a pasted link can be saved as.
  Future<LinkInfo> inspect(String url, {Map<String, String> access = const {}}) async {
    final id = youtubeIdOf(url);
    if (id != null) {
      try {
        final info = await _direct.video(id);
        return LinkInfo(
          url: url,
          videoId: id,
          title: info.title,
          artist: info.artist,
          duration: info.duration,
          thumbnail: info.thumbnail,
          site: info.site,
          live: info.live,
          formats: info.formats,
          infoFile: await _writeInfo(id, info),
        );
      } on Object catch (e) {
        debugPrint('Direct link check failed, using yt-dlp: $e');
      }
    }
    await _requireInternet();
    final probed = await Native.probe(url, access: access).timeout(_probeLimit);
    return LinkInfo.fromProbe(url, probed).withAccess(access);
  }

  /// A source the video player can open, for a file on the phone or a page anywhere.
  Future<VideoSource> watch(Track track, {Map<String, String> access = const {}}) async {
    if (!track.isOnline) return VideoSource(Uri.parse(track.uri));
    final height = store.videoHeight;
    final id = track.isYouTube ? track.videoId : youtubeIdOf(track.uri);
    if (id != null) {
      try {
        final info = await _direct.video(id);
        final dir = Directory('${(await getTemporaryDirectory()).path}/video');
        await dir.create(recursive: true);
        final file = File('${dir.path}/$id.mpd');
        await file.writeAsString(dashManifest(info, maxHeight: height));
        return VideoSource(Uri.file(file.path), kind: 'dash');
      } on Object catch (e) {
        debugPrint('Direct video failed, using yt-dlp: $e');
      }
    }
    await _requireInternet();
    final info = await Native.resolveVideo(track.uri, height: height, access: access).timeout(_lookupLimit);
    final protocol = info['protocol'] as String;
    return VideoSource(
      Uri.parse(info['url'] as String),
      headers: (info['headers'] as Map).cast<String, String>(),
      kind: protocol.contains('m3u8')
          ? 'hls'
          : protocol.contains('dash')
              ? 'dash'
              : 'progressive',
    );
  }

  Future<void> _requireInternet() async {
    if (!await Native.isOnline()) throw const OfflineException();
  }

  /// Saved where Engine.kt keeps its own, so the download can pick it up and clean it away.
  Future<String> _writeInfo(String id, LinkInfo info) async {
    final dir = Directory('${(await getTemporaryDirectory()).path}/info');
    await dir.create(recursive: true);
    final file = File('${dir.path}/$id.json');
    await file.writeAsString(YouTubeDirect.ytDlpInfo(info));
    return file.path;
  }

  /// Stream URLs last for hours, so playing a track twice does not look it up twice.
  Future<ResolvedStream> resolve(Track track) async {
    final cached = _streams[track.id];
    if (cached != null && cached.isFresh) return cached;
    return _pending[track.id] ??= _lookup(track).timeout(_lookupLimit).whenComplete(() {
      // Block body on purpose: whenComplete waits on a returned Future, and remove returns this one.
      _pending.remove(track.id);
    });
  }

  /// Fetches the next track's stream early so skipping does not wait for it. Failures are fine here.
  void prepare(Track track) {
    if (track.isOnline) resolve(track).ignore();
  }

  /// Called when a stream would not play. The next lookup goes through yt-dlp, which can
  /// follow changes at YouTube that the direct request cannot.
  void forget(Track track) {
    _streams.remove(track.id);
    _directFailed.add(track.id);
  }

  Future<ResolvedStream> _lookup(Track track) async {
    final metered = await Native.isMetered();
    final quality = metered ? store.qualityMobile : store.qualityWifi;
    final stream = await _lookupDirect(track, quality) ?? await _lookupWithYtDlp(track, quality);
    _streams[track.id] = stream;
    return stream;
  }

  Future<ResolvedStream?> _lookupDirect(Track track, String quality) async {
    if (!track.isYouTube || _directFailed.contains(track.id)) return null;
    try {
      final info = await _direct.video(track.videoId);
      final format = pickAudioStream(info.formats, quality);
      return _stream(
        format.url,
        {'User-Agent': YouTubeDirect.agent},
        format.audioCodec,
        format.kbps,
      );
    } on Object catch (e) {
      debugPrint('Direct lookup failed, using yt-dlp: $e');
      return null;
    }
  }

  Future<ResolvedStream> _lookupWithYtDlp(Track track, String quality) async {
    await _requireInternet();
    final info = await Native.resolve(track.uri, quality);
    // yt-dlp may have fallen back to a client whose links stay locked during the pre-roll ad.
    // Asking any earlier is a 403, which looks exactly like a dead link.
    final ready = DateTime.fromMillisecondsSinceEpoch((info['availableAt'] as num).toInt() * 1000);
    final wait = ready.difference(DateTime.now());
    if (wait > Duration.zero) await Future<void>.delayed(wait);
    return _stream(
      info['url'] as String,
      (info['headers'] as Map).cast<String, String>(),
      info['acodec'] as String,
      (info['abr'] as num).toDouble(),
    );
  }

  ResolvedStream _stream(String url, Map<String, String> headers, String codec, double kbps) =>
      ResolvedStream(
        url,
        // ExoPlayer sends no Range header from position 0, and YouTube stalls such requests.
        // Seeking still works because ExoPlayer overrides this header with its own.
        {...headers, 'Range': 'bytes=0-'},
        _expiryOf(url),
        '${_codecName(codec)} · ${kbps.round()} kbps',
      );

  String _codecName(String codec) {
    final name = codec.split('.').first.toUpperCase();
    return name == 'MP4A' ? 'AAC' : name;
  }

  DateTime _expiryOf(String url) {
    final seconds = int.tryParse(Uri.parse(url).queryParameters['expire'] ?? '');
    if (seconds == null) return DateTime.now().add(const Duration(minutes: 30));
    return DateTime.fromMillisecondsSinceEpoch(seconds * 1000).subtract(const Duration(minutes: 5));
  }
}
