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

/// Likes, playlists, history and settings, kept in one JSON file.
class Store extends ChangeNotifier {
  static const _historyLimit = 100;
  static const _sessionLimit = 300;

  late final File _file;
  Timer? _saveTimer;

  final List<Track> liked = [];
  final List<Playlist> playlists = [];
  final List<Track> history = [];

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
      List<Track> tracks(String key) =>
          ((data[key] as List?) ?? []).map((t) => Track.fromJson(t as Map<String, dynamic>)).toList();
      liked.addAll(tracks('liked'));
      history.addAll(tracks('history'));
      playlists.addAll(
          ((data['playlists'] as List?) ?? []).map((p) => Playlist.fromJson(p as Map<String, dynamic>)));
      qualityWifi = data['qualityWifi'] as String? ?? qualityWifi;
      qualityMobile = data['qualityMobile'] as String? ?? qualityMobile;
      mp3Bitrate = data['mp3Bitrate'] as int? ?? mp3Bitrate;
      mp4Height = data['mp4Height'] as int? ?? mp4Height;
      minSeconds = data['minSeconds'] as int? ?? minSeconds;
      theme = data['theme'] as String? ?? theme;
      eqEnabled = data['eqEnabled'] as bool? ?? false;
      eqGains = ((data['eqGains'] as List?) ?? []).map((g) => (g as num).toDouble()).toList();
      final queue = tracks('queue');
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
        'qualityWifi': qualityWifi,
        'qualityMobile': qualityMobile,
        'mp3Bitrate': mp3Bitrate,
        'mp4Height': mp4Height,
        'minSeconds': minSeconds,
        'theme': theme,
        'eqEnabled': eqEnabled,
        'eqGains': eqGains,
        'queue': session?.queue ?? const <Track>[],
        'queueIndex': session?.index ?? 0,
        'queuePosition': session?.position.inMilliseconds ?? 0,
      }));
      tmp.renameSync(_file.path);
    });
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
