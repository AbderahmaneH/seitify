import '../model/track.dart';

const _audioExts = {'mp3', 'm4a', 'aac', 'ogg', 'oga', 'opus', 'flac', 'wav'};
const _videoExts = {'mp4', 'webm', 'mkv', 'mov', 'flv', 'avi', 'ogv', '3gp', 'ts', 'm4v'};

const _mp3Bitrates = [320, 192, 128];
const _mp4Heights = [1080, 720, 480, 360];

/// Below this nobody picks a video on purpose, unless the site offers nothing better.
const _minHeight = 360;

/// Normal stops here so it does not reach for a file that costs more data but sounds the same.
const _normalKbps = 135;
const _saverKbps = 56;

/// One stream a site offers, from yt-dlp or from YouTube directly.
class MediaFormat {
  const MediaFormat({
    required this.id,
    required this.ext,
    this.videoCodec = '',
    this.audioCodec = '',
    this.height = 0,
    this.kbps = 0,
    this.size = 0,
    this.url = '',
    this.direct = true,
    this.width = 0,
    this.fps = 0,
    this.initRange = '',
    this.indexRange = '',
  });

  factory MediaFormat.fromProbe(Map<String, dynamic> m) => MediaFormat(
        id: m['id'] as String,
        ext: m['ext'] as String,
        videoCodec: m['vcodec'] as String,
        audioCodec: m['acodec'] as String,
        height: (m['height'] as num).toInt(),
        kbps: (m['tbr'] as num).toDouble(),
        size: (m['size'] as num).toInt(),
        direct: m['direct'] as bool,
      );

  final String id;
  final String ext;

  /// `none` means the stream has no such track. Empty means the site did not say.
  final String videoCodec;
  final String audioCodec;
  final int height;
  final double kbps;
  final int size;
  final String url;

  /// False for segmented streams such as HLS, whose size is only an estimate.
  final bool direct;

  final int width;
  final int fps;

  /// Byte ranges of the header and the seek index inside the file, as `start-end`. YouTube gives
  /// these, and they are what lets a player stream picture and sound as separate files.
  final String initRange;
  final String indexRange;

  bool get hasVideo => videoCodec.isEmpty ? _videoExts.contains(ext) : videoCodec != 'none';
  bool get hasAudio => audioCodec.isEmpty ? !hasVideo || _videoExts.contains(ext) : audioCodec != 'none';
  bool get isOpus => audioCodec.startsWith('opus');
  bool get isH264 => videoCodec.startsWith('avc');

  int bytesFor(Duration length) => size > 0 ? size : (kbps * length.inSeconds * 125).round();
}

/// What the native side needs to save one choice.
class DownloadSpec {
  const DownloadSpec({
    required this.kind,
    required this.label,
    this.quality = 0,
    this.selector = '',
    this.convert = '',
  });

  /// `mp3` and `mp4` are the converting paths. `audio` and `video` save a chosen stream as it is.
  final String kind;

  /// The format name shown in the downloads list.
  final String label;

  /// Bitrate for `mp3`, height for `mp4`.
  final int quality;

  /// A yt-dlp format selector, for `audio` and `video`.
  final String selector;

  /// An audio container to rewrap into, for `audio`.
  final String convert;
}

class SaveOption {
  const SaveOption({required this.label, required this.spec, this.size = 0});

  final String label;
  final DownloadSpec spec;
  final int size;
}

/// A file type this link can be saved as, with the qualities it comes in.
class SaveFormat {
  const SaveFormat({
    required this.name,
    required this.isVideo,
    required this.options,
    this.note = '',
  });

  final String name;
  final bool isVideo;
  final List<SaveOption> options;
  final String note;
}

List<SaveFormat> saveFormats(List<MediaFormat> formats, Duration length) {
  final video = formats.where((f) => f.hasVideo).toList();
  final audio = formats
      .where((f) => !f.hasVideo && f.hasAudio && (f.audioCodec.isNotEmpty || _audioExts.contains(f.ext)))
      .toList()
    ..sort((a, b) => b.kbps.compareTo(a.kbps));
  return [
    if (formats.any((f) => f.hasAudio)) _mp3(length),
    ..._originalAudio(audio, length),
    if (video.isNotEmpty) _mp4(video, audio, length),
    ..._originalVideo(video, audio, length),
  ];
}

/// Playlists are read as a flat list with no stream details, so these choices are not checked.
List<SaveFormat> playlistFormats() => [
      _mp3(Duration.zero),
      SaveFormat(
        name: 'MP4',
        isVideo: true,
        options: [
          for (final h in _mp4Heights)
            SaveOption(label: '${h}p', spec: DownloadSpec(kind: 'mp4', label: 'MP4', quality: h)),
        ],
      ),
    ];

SaveFormat _mp3(Duration length) => SaveFormat(
      name: 'MP3',
      isVideo: false,
      options: [
        for (final kbps in _mp3Bitrates)
          SaveOption(
            label: '$kbps kbps',
            size: kbps * length.inSeconds * 125,
            spec: DownloadSpec(kind: 'mp3', label: 'MP3', quality: kbps),
          ),
      ],
    );

List<SaveFormat> _originalAudio(List<MediaFormat> audio, Duration length) {
  final groups = <String, List<MediaFormat>>{};
  for (final f in audio) {
    // MP3 is already on offer, and that path also adds the cover.
    if (f.ext == 'mp3') continue;
    groups.putIfAbsent(f.isOpus ? 'OPUS' : f.ext.toUpperCase(), () => []).add(f);
  }
  return [
    for (final MapEntry(key: name, value: list) in groups.entries)
      SaveFormat(
        name: name,
        isVideo: false,
        options: _distinct(list, (f) => '${f.kbps.round()} kbps', (f, label) => SaveOption(
              label: f.kbps > 0 ? label : 'Original',
              size: f.bytesFor(length),
              spec: DownloadSpec(
                kind: 'audio',
                label: name,
                selector: f.id,
                convert: name == 'OPUS' ? 'opus' : '',
              ),
            )),
      ),
  ];
}

SaveFormat _mp4(List<MediaFormat> video, List<MediaFormat> audio, Duration length) {
  final native = video.where((f) => f.ext == 'mp4').toList();
  final pool = native.isEmpty ? video : native;
  final sound = _bestAudio(audio, 'm4a');
  return SaveFormat(
    name: 'MP4',
    isVideo: true,
    note: native.isEmpty ? 'This site has no MP4, so it gets converted, which takes longer' : '',
    options: [
      for (final height in _heights(pool))
        () {
          final f = _bestAt(pool, height);
          return SaveOption(
            label: height > 0 ? '${height}p' : 'Best quality',
            size: f.bytesFor(length) + (f.hasAudio ? 0 : sound?.bytesFor(length) ?? 0),
            spec: DownloadSpec(kind: 'mp4', label: 'MP4', quality: height > 0 ? height : 2160),
          );
        }(),
    ],
  );
}

List<SaveFormat> _originalVideo(List<MediaFormat> video, List<MediaFormat> audio, Duration length) {
  final groups = <String, List<MediaFormat>>{};
  for (final f in video) {
    if (f.ext != 'mp4') groups.putIfAbsent(f.ext, () => []).add(f);
  }
  return [
    for (final MapEntry(key: ext, value: list) in groups.entries)
      () {
        final sound = _bestAudio(audio, ext);
        return SaveFormat(
          name: ext.toUpperCase(),
          isVideo: true,
          options: [
            for (final height in _heights(list))
              () {
                final f = _bestAt(list, height);
                return SaveOption(
                  label: height > 0 ? '${height}p' : 'Best quality',
                  size: f.bytesFor(length) + (f.hasAudio ? 0 : sound?.bytesFor(length) ?? 0),
                  spec: DownloadSpec(
                    kind: 'video',
                    label: ext.toUpperCase(),
                    selector: f.hasAudio ? f.id : '${f.id}+bestaudio[ext=$ext]/${f.id}+bestaudio',
                  ),
                );
              }(),
          ],
        );
      }(),
  ];
}

List<SaveOption> _distinct(
  List<MediaFormat> list,
  String Function(MediaFormat) key,
  SaveOption Function(MediaFormat, String) build,
) {
  final seen = <String>{};
  return [
    for (final f in list)
      if (seen.add(key(f))) build(f, key(f)),
  ];
}

List<int> _heights(List<MediaFormat> formats) {
  final all = formats.map((f) => f.height).toSet().toList()..sort((a, b) => b.compareTo(a));
  final useful = all.where((h) => h >= _minHeight).toList();
  return useful.isEmpty ? all : useful;
}

/// Prefers what most phones can play, and a real file over a segmented stream.
MediaFormat _bestAt(List<MediaFormat> formats, int height) {
  final at = formats.where((f) => f.height == height).toList();
  int score(MediaFormat f) => (f.isH264 ? 2 : 0) + (f.direct ? 1 : 0);
  at.sort((a, b) {
    final byScore = score(b).compareTo(score(a));
    return byScore != 0 ? byScore : b.kbps.compareTo(a.kbps);
  });
  return at.first;
}

MediaFormat? _bestAudio(List<MediaFormat> audio, String ext) {
  for (final f in audio) {
    if (f.ext == ext) return f;
  }
  return audio.firstOrNull;
}

/// Picks the same stream the yt-dlp selectors in Engine.kt would.
MediaFormat pickAudioStream(List<MediaFormat> formats, String quality) {
  final audio = formats.where((f) => !f.hasVideo && f.hasAudio && f.url.isNotEmpty).toList()
    ..sort((a, b) => a.kbps.compareTo(b.kbps));
  if (audio.isEmpty) throw StateError('No audio stream');
  if (quality == 'high') return audio.last;
  final limit = quality == 'saver' ? _saverKbps : _normalKbps;
  return audio.lastWhere((f) => f.kbps <= limit, orElse: () => audio.first);
}

final _youtubeId = RegExp(r'^[\w-]{11}$');
final _hostPrefix = RegExp(r'^(www|m|music)\.');
const _idPaths = {'shorts', 'embed', 'live', 'v'};

/// The video id in any YouTube link, or null for anything else, including whole playlists.
String? youtubeIdOf(String url) {
  final uri = Uri.tryParse(url.trim());
  if (uri == null) return null;
  final host = uri.host.replaceFirst(_hostPrefix, '');
  final path = uri.pathSegments;
  String? id;
  if (host == 'youtu.be') {
    id = path.firstOrNull;
  } else if (host == 'youtube.com' || host == 'youtube-nocookie.com') {
    if (path.firstOrNull == 'watch') {
      id = uri.queryParameters['v'];
    } else if (path.length >= 2 && _idPaths.contains(path[0])) {
      id = path[1];
    }
  }
  return id != null && _youtubeId.hasMatch(id) ? id : null;
}

/// Everything known about a pasted link.
class LinkInfo {
  const LinkInfo({
    required this.url,
    required this.title,
    this.artist = '',
    this.duration = Duration.zero,
    this.thumbnail = '',
    this.site = '',
    this.videoId = '',
    this.count = 1,
    this.live = false,
    this.formats = const [],
    this.protected = false,
    this.infoFile = '',
    this.access = const {},
  });

  factory LinkInfo.fromProbe(String url, Map<String, dynamic> m) {
    final formats = (m['formats'] as List).map((f) => (f as Map).cast<String, dynamic>());
    return LinkInfo(
      url: url,
      title: m['title'] as String,
      artist: m['artist'] as String,
      duration: Duration(seconds: (m['duration'] as num).toInt()),
      thumbnail: m['thumbnail'] as String,
      site: siteName(m['site'] as String, url),
      videoId: m['videoId'] as String,
      count: m['count'] as int,
      live: m['live'] as bool,
      protected: m['protected'] as bool,
      infoFile: m['infoFile'] as String,
      formats: formats.map(MediaFormat.fromProbe).toList(),
    );
  }

  final String url;
  final String title;
  final String artist;
  final Duration duration;
  final String thumbnail;
  final String site;
  final String videoId;
  final int count;
  final bool live;
  final List<MediaFormat> formats;

  /// Every stream is locked with DRM, which yt-dlp will not touch.
  final bool protected;

  /// A file holding stream details, which saves yt-dlp from reading the page a second time.
  final String infoFile;

  /// Cookies, referrer and browser the link was found with, for sites that check them.
  final Map<String, String> access;

  bool get hasVideo => isPlaylist || formats.any((f) => f.hasVideo);

  LinkInfo withAccess(Map<String, String> value) => LinkInfo(
        url: url,
        title: title,
        artist: artist,
        duration: duration,
        thumbnail: thumbnail,
        site: site,
        videoId: videoId,
        count: count,
        live: live,
        formats: formats,
        protected: protected,
        infoFile: infoFile,
        access: value,
      );

  bool get isPlaylist => count > 1;

  /// A video opened from inside a playlist, which can be saved alone or with the rest.
  bool get inPlaylist {
    final list = Uri.tryParse(url)?.queryParameters['list'];
    // RD lists are YouTube's endless automatic mixes.
    return isPlaylist || (list != null && !list.startsWith('RD'));
  }

  List<SaveFormat> get saves =>
      blocked != null ? const [] : (isPlaylist ? playlistFormats() : saveFormats(formats, duration));

  /// Why nothing can be saved, or null when something can.
  String? get blocked {
    if (live) return 'This is a live stream. Try again after it ends.';
    if (isPlaylist) return null;
    if (protected) return 'The site locks this video with DRM, so it cannot be saved.';
    if (formats.isEmpty) return 'No video or audio was found at this link.';
    return null;
  }

  /// The one-line answer to "can I save this?".
  String get verdict {
    if (isPlaylist) return '$count items. Each one is saved separately.';
    final audio = formats.any((f) => f.hasAudio);
    final video = formats.any((f) => f.hasVideo);
    if (audio && video) return 'You can save this as audio or video';
    return video ? 'Video only. This link has no sound.' : 'Audio only. This link has no video.';
  }

  Track get track {
    if (videoId.isNotEmpty) {
      final (cleanTitle, cleanArtist) = splitVideoTitle(title, artist);
      return Track.youtube(
        videoId: videoId,
        title: cleanTitle,
        artist: cleanArtist,
        duration: duration,
        thumbnail: thumbnail.isEmpty ? null : thumbnail,
      );
    }
    return Track(
      id: 'web:$url',
      uri: url,
      title: title,
      artist: artist.isEmpty ? site : artist,
      duration: duration,
      thumbnail: thumbnail.isEmpty ? null : thumbnail,
    );
  }
}

/// The name to show for where a link came from. yt-dlp's fallback reader is called Generic,
/// so the web address is used instead.
String siteName(String extractor, String url) {
  if (extractor.isNotEmpty && extractor != 'Generic') return extractor;
  final host = Uri.tryParse(url)?.host ?? '';
  return host.startsWith('www.') ? host.substring(4) : host;
}

String formatSize(int bytes) {
  if (bytes >= 1000000000) return '${(bytes / 1000000000).toStringAsFixed(1)} GB';
  if (bytes >= 10000000) return '${(bytes / 1000000).round()} MB';
  if (bytes >= 1000000) return '${(bytes / 1000000).toStringAsFixed(1)} MB';
  return '${(bytes / 1000).round()} KB';
}
