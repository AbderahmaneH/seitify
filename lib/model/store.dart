import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart' show ThemeMode;
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import 'track.dart';

class Session {
  const Session(this.queue, this.index, this.position);

  final List<Track> queue;
  final int index;
  final Duration position;
}

/// What a backup brought back.
class RestoreResult {
  const RestoreResult(this.liked, this.playlists);

  final int liked;
  final int playlists;
}

/// Likes, playlists, history and settings, kept in one JSON file.
class Store extends ChangeNotifier {
  static const _historyLimit = 100;
  static const _sessionLimit = 300;
  static const _searchLimit = 12;
  static const backupKind = 'seitify-backup';

  late final File _file;
  Timer? _saveTimer;

  final List<Track> liked = [];
  final List<Playlist> playlists = [];
  final List<Track> history = [];
  final List<String> searches = [];

  String qualityWifi = 'normal';
  String qualityMobile = 'saver';
  int mp3Bitrate = 192;
  int mp4Height = 720;
  int minSeconds = 30;
  bool eqEnabled = false;
  List<double> eqGains = [];
  Session? session;

  /// `system`, `light` or `dark`.
  String theme = 'system';

  /// One of the ids in `accents` in theme.dart.
  String accent = 'apricot';

  String name = 'Seita';

  /// Shown instead of the time-of-day greeting when not empty.
  String greeting = '';

  /// `record` shows the sleeve and spinning record, `cover` only the cover.
  String playerStyle = 'record';

  /// The current song's colours behind the screens.
  bool ambient = true;
  bool reduceMotion = false;
  bool haptics = true;
  bool skipSilence = false;

  /// Lifts quiet songs, for noisy places.
  bool boost = false;

  /// Keeps playing similar songs when the queue ends.
  bool autoplay = true;
  bool keepSearches = true;

  /// The format the link sheet starts on.
  String saveFormat = 'MP3';

  /// `stable` or `nightly` yt-dlp.
  String engineChannel = 'stable';

  /// `player` or `audio`.
  String videosOpenIn = 'player';
  int videoHeight = 720;

  ThemeMode get themeMode => switch (theme) {
        'light' => ThemeMode.light,
        'dark' => ThemeMode.dark,
        _ => ThemeMode.system,
      };

  Future<void> load() async {
    final dir = await getApplicationDocumentsDirectory();
    _file = File('${dir.path}/seitify.json');
    if (!await _file.exists()) return;
    try {
      final data = jsonDecode(await _file.readAsString()) as Map<String, dynamic>;
      liked.addAll(_tracks(data['liked']));
      history.addAll(_tracks(data['history']));
      playlists.addAll(_playlists(data['playlists']));
      searches.addAll(((data['searches'] as List?) ?? []).cast<String>());
      _applySettings(data);
      final queue = _tracks(data['queue']);
      final index = data['queueIndex'] as int? ?? 0;
      if (queue.isNotEmpty && index < queue.length) {
        session = Session(queue, index, Duration(milliseconds: data['queuePosition'] as int? ?? 0));
      }
    } on Object catch (e) {
      // A damaged file must not stop the app from opening; keep a copy to recover from.
      debugPrint('Could not read saved data: $e');
      await _file.copy('${_file.path}.bad');
    }
  }

  static List<Track> _tracks(Object? list) =>
      ((list as List?) ?? []).map((t) => Track.fromJson(t as Map<String, dynamic>)).toList();

  static List<Playlist> _playlists(Object? list) =>
      ((list as List?) ?? []).map((p) => Playlist.fromJson(p as Map<String, dynamic>)).toList();

  /// Every preference, in one place so the save file and backups can never disagree.
  Map<String, Object?> _settings() => {
        'qualityWifi': qualityWifi,
        'qualityMobile': qualityMobile,
        'mp3Bitrate': mp3Bitrate,
        'mp4Height': mp4Height,
        'minSeconds': minSeconds,
        'theme': theme,
        'accent': accent,
        'name': name,
        'greeting': greeting,
        'playerStyle': playerStyle,
        'ambient': ambient,
        'reduceMotion': reduceMotion,
        'haptics': haptics,
        'skipSilence': skipSilence,
        'boost': boost,
        'autoplay': autoplay,
        'keepSearches': keepSearches,
        'saveFormat': saveFormat,
        'engineChannel': engineChannel,
        'videosOpenIn': videosOpenIn,
        'videoHeight': videoHeight,
        'eqEnabled': eqEnabled,
        'eqGains': eqGains,
      };

  void _applySettings(Map<String, dynamic> data) {
    T read<T>(String key, T fallback) => data[key] is T ? data[key] as T : fallback;
    qualityWifi = read('qualityWifi', qualityWifi);
    qualityMobile = read('qualityMobile', qualityMobile);
    mp3Bitrate = read('mp3Bitrate', mp3Bitrate);
    mp4Height = read('mp4Height', mp4Height);
    minSeconds = read('minSeconds', minSeconds);
    theme = read('theme', theme);
    accent = read('accent', accent);
    name = read('name', name);
    greeting = read('greeting', greeting);
    playerStyle = read('playerStyle', playerStyle);
    ambient = read('ambient', ambient);
    reduceMotion = read('reduceMotion', reduceMotion);
    haptics = read('haptics', haptics);
    skipSilence = read('skipSilence', skipSilence);
    boost = read('boost', boost);
    autoplay = read('autoplay', autoplay);
    keepSearches = read('keepSearches', keepSearches);
    saveFormat = read('saveFormat', saveFormat);
    engineChannel = read('engineChannel', engineChannel);
    videosOpenIn = read('videosOpenIn', videosOpenIn);
    videoHeight = read('videoHeight', videoHeight);
    eqEnabled = read('eqEnabled', eqEnabled);
    eqGains = ((data['eqGains'] as List?) ?? eqGains).map((g) => (g as num).toDouble()).toList();
  }

  void _changed() {
    notifyListeners();
    _save();
  }

  void _save() {
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 600), () {
      final tmp = File('${_file.path}.tmp');
      tmp.writeAsStringSync(jsonEncode({
        'liked': liked,
        'history': history,
        'playlists': playlists,
        'searches': searches,
        ..._settings(),
        'queue': session?.queue ?? const <Track>[],
        'queueIndex': session?.index ?? 0,
        'queuePosition': session?.position.inMilliseconds ?? 0,
      }));
      tmp.renameSync(_file.path);
    });
  }

  /// Likes, playlists, history and settings. The queue is left out, as it is only for this phone.
  String exportBackup(DateTime now) => const JsonEncoder.withIndent(' ').convert({
        'kind': backupKind,
        'version': 1,
        'created': now.toIso8601String(),
        'liked': liked,
        'playlists': playlists,
        'history': history,
        'settings': _settings(),
      });

  /// Adds what the backup has to what is here, so restoring never loses anything new.
  RestoreResult restoreBackup(String text) {
    final Object? decoded;
    try {
      decoded = jsonDecode(text);
    } on FormatException {
      throw const FormatException('That file is not a Seitify backup');
    }
    if (decoded is! Map<String, dynamic> || decoded['kind'] != backupKind) {
      throw const FormatException('That file is not a Seitify backup');
    }
    final newLikes = _tracks(decoded['liked']).where((t) => !liked.contains(t)).toList();
    liked.addAll(newLikes);
    final ids = playlists.map((p) => p.id).toSet();
    final newLists = _playlists(decoded['playlists']).where((p) => !ids.contains(p.id)).toList();
    playlists.addAll(newLists);
    for (final t in _tracks(decoded['history'])) {
      if (!history.contains(t) && history.length < _historyLimit) history.add(t);
    }
    final settings = decoded['settings'];
    if (settings is Map<String, dynamic>) _applySettings(settings);
    _changed();
    return RestoreResult(newLikes.length, newLists.length);
  }

  bool isLiked(Track t) => liked.contains(t);

  void toggleLike(Track t) {
    if (!liked.remove(t)) liked.insert(0, t);
    _changed();
  }

  void addHistory(Track t) {
    history
      ..remove(t)
      ..insert(0, t);
    if (history.length > _historyLimit) history.removeLast();
    _changed();
  }

  void clearHistory() {
    history.clear();
    _changed();
  }

  void addSearch(String query) {
    if (!keepSearches) return;
    final text = query.trim();
    if (text.isEmpty || text.startsWith('http')) return;
    searches
      ..removeWhere((s) => s.toLowerCase() == text.toLowerCase())
      ..insert(0, text);
    if (searches.length > _searchLimit) searches.removeLast();
    _changed();
  }

  void removeSearch(String query) {
    searches.remove(query);
    _changed();
  }

  void clearSearches() {
    searches.clear();
    _changed();
  }

  Playlist createPlaylist(String name) {
    final playlist = Playlist(id: DateTime.now().microsecondsSinceEpoch.toString(), name: name);
    playlists.add(playlist);
    _changed();
    return playlist;
  }

  void renamePlaylist(Playlist p, String name) {
    p.name = name;
    _changed();
  }

  void deletePlaylist(Playlist p) {
    playlists.remove(p);
    _changed();
  }

  void addToPlaylist(Playlist p, Track t) {
    if (!p.tracks.contains(t)) p.tracks.add(t);
    _changed();
  }

  void removeFromPlaylist(Playlist p, Track t) {
    p.tracks.remove(t);
    _changed();
  }

  void reorderPlaylist(Playlist p, int from, int to) {
    p.tracks.insert(to, p.tracks.removeAt(from));
    _changed();
  }

  void update(void Function(Store) change) {
    change(this);
    _changed();
  }

  /// Called often while playing, so it saves without rebuilding the UI.
  void saveSession(List<Track> queue, int index, Duration position) {
    final start = (index - _sessionLimit ~/ 2).clamp(0, queue.length);
    final kept = queue.sublist(start, (start + _sessionLimit).clamp(0, queue.length));
    session = Session(kept, index - start, position);
    _save();
  }
}

/// The line at the top of Home. A custom greeting wins; otherwise it follows the time of day.
String greetingFor(DateTime now, {required String name, String custom = ''}) {
  final own = custom.trim();
  if (own.isNotEmpty) return own;
  final hour = now.hour;
  final part = hour < 5
      ? 'Up late'
      : hour < 12
          ? 'Good morning'
          : hour < 18
              ? 'Good afternoon'
              : 'Good evening';
  final who = name.trim();
  return who.isEmpty ? part : '$part, $who';
}
