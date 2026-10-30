/// Anything that can be played: a file on the phone, or a page yt-dlp can resolve.
class Track {
  const Track({
    required this.id,
    required this.title,
    required this.uri,
    this.artist = unknownArtist,
    this.album = '',
    this.duration = Duration.zero,
    this.thumbnail,
    this.isVideo = false,
    this.folder = '',
    this.added = 0,
    this.albumId = 0,
  });

  static const unknownArtist = 'Unknown artist';

  /// `audio:12` or `video:12` for files, `yt:VIDEOID` or `web:URL` for online.
  final String id;
  final String title;
  final String artist;
  final String album;
  final Duration duration;

  /// `content://` for files, the web page for online tracks.
  final String uri;
  final String? thumbnail;
  final bool isVideo;
  final String folder;
  final int added;
  final int albumId;

  bool get isOnline => !uri.startsWith('content://');
  bool get isYouTube => id.startsWith('yt:');
  String get videoId => id.substring(3);

  factory Track.fromScan(Map<String, dynamic> m) {
    final artist = m['artist'] as String?;
    return Track(
      id: m['id'] as String,
      uri: m['uri'] as String,
      title: (m['title'] as String?) ?? 'Untitled',
      artist: artist == null || artist.isEmpty || artist == '<unknown>' ? unknownArtist : artist,
      album: (m['album'] as String?) ?? '',
      duration: Duration(milliseconds: m['duration'] as int),
      folder: (m['folder'] as String?) ?? '',
      added: m['added'] as int,
      albumId: m['albumId'] as int,
      isVideo: m['isVideo'] as bool,
    );
  }

  factory Track.youtube({
    required String videoId,
    required String title,
    required String artist,
    required Duration duration,
    String? thumbnail,
  }) =>
      Track(
        id: 'yt:$videoId',
        uri: 'https://www.youtube.com/watch?v=$videoId',
        title: title,
        artist: artist,
        duration: duration,
        thumbnail: thumbnail ?? 'https://i.ytimg.com/vi/$videoId/hqdefault.jpg',
      );

  factory Track.fromJson(Map<String, dynamic> m) => Track(
        id: m['id'] as String,
        uri: m['uri'] as String,
        title: m['title'] as String,
        artist: m['artist'] as String,
        album: m['album'] as String? ?? '',
        duration: Duration(milliseconds: m['ms'] as int? ?? 0),
        thumbnail: m['thumb'] as String?,
        isVideo: m['video'] as bool? ?? false,
        folder: m['folder'] as String? ?? '',
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'uri': uri,
        'title': title,
        'artist': artist,
        'album': album,
        'ms': duration.inMilliseconds,
        'thumb': thumbnail,
        'video': isVideo,
        'folder': folder,
      };

  @override
  bool operator ==(Object other) => other is Track && other.id == id;

  @override
  int get hashCode => id.hashCode;
}

class Playlist {
  Playlist({required this.id, required this.name, List<Track>? tracks}) : tracks = tracks ?? [];

  final String id;
  String name;
  final List<Track> tracks;

  factory Playlist.fromJson(Map<String, dynamic> m) => Playlist(
        id: m['id'] as String,
        name: m['name'] as String,
        tracks: (m['tracks'] as List).map((t) => Track.fromJson(t as Map<String, dynamic>)).toList(),
      );

  Map<String, dynamic> toJson() => {'id': id, 'name': name, 'tracks': tracks};
}

final _titleNoise = RegExp(
  r'\s*[\(\[][^\)\]]*(official|lyrics?|audio|video|visuali[sz]er|\bhd\b|\b4k\b|remaster(ed)?)[^\)\]]*[\)\]]',
  caseSensitive: false,
);
final _artistDashTitle = RegExp(r'^(.+?)\s+[-–—]\s+(.+)$');
final _topicSuffix = RegExp(r' - Topic$');

bool _sameName(String a, String b) =>
    a.replaceAll(' ', '').toLowerCase() == b.replaceAll(' ', '').toLowerCase();

/// Turns `Artist - Song (Official Video)` into a clean title and artist.
(String, String) splitVideoTitle(String raw, String channel) {
  final title = raw.replaceAll(_titleNoise, '').trim();
  final artist = channel.replaceFirst(_topicSuffix, '');
  final match = _artistDashTitle.firstMatch(title);
  if (match == null) return (title, artist);
  final left = match[1]!.trim();
  final right = match[2]!.trim();
  // Most videos say `Artist - Song`, but some channels write `Song - Artist`.
  return _sameName(right, artist) ? (left, right) : (right, left);
}

String formatDuration(Duration d) {
  final seconds = (d.inSeconds % 60).toString().padLeft(2, '0');
  if (d.inHours > 0) {
    final minutes = (d.inMinutes % 60).toString().padLeft(2, '0');
    return '${d.inHours}:$minutes:$seconds';
  }
  return '${d.inMinutes}:$seconds';
}
