import 'package:flutter/foundation.dart';

import '../native.dart';
import 'track.dart';

class TrackGroup {
  TrackGroup(this.name, this.subtitle, this.tracks);

  final String name;
  final String subtitle;
  final List<Track> tracks;
}

/// Audio and video files on the phone.
class Library extends ChangeNotifier {
  Library(this.minSeconds);

  final int Function() minSeconds;

  bool permission = false;
  bool scanning = false;
  List<Track> songs = [];
  List<Track> videos = [];

  Future<void> start() async {
    permission = await Native.hasMediaPermission();
    if (permission) await refresh();
    notifyListeners();
  }

  Future<void> requestPermission() async {
    permission = await Native.requestMediaPermission();
    notifyListeners();
    if (permission) await refresh();
  }

  Future<void> refresh() async {
    scanning = true;
    notifyListeners();
    final all = (await Native.scanLibrary(minSeconds())).map(Track.fromScan).toList();
    songs = all.where((t) => !t.isVideo).toList();
    videos = all.where((t) => t.isVideo).toList();
    scanning = false;
    notifyListeners();
  }

  List<TrackGroup> get albums => _group(songs, (t) => t.album, (t) => t.artist);

  List<TrackGroup> get artists =>
      _group(songs, (t) => t.artist, (t) => '').map(_countAsSubtitle).toList();

  List<TrackGroup> get folders =>
      _group([...songs, ...videos], (t) => t.folder, (t) => '').map(_countAsSubtitle).toList();

  TrackGroup _countAsSubtitle(TrackGroup g) =>
      TrackGroup(g.name, '${g.tracks.length} ${g.tracks.length == 1 ? 'track' : 'tracks'}', g.tracks);

  List<TrackGroup> _group(
    List<Track> tracks,
    String Function(Track) key,
    String Function(Track) subtitle,
  ) {
    final groups = <String, List<Track>>{};
    for (final t in tracks) {
      final name = key(t).isEmpty ? 'Unknown' : key(t);
      groups.putIfAbsent(name, () => []).add(t);
    }
    final result = groups.entries
        .map((e) => TrackGroup(e.key, subtitle(e.value.first), e.value))
        .toList()
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return result;
  }
}
