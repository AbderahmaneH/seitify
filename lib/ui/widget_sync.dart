import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';

import '../audio/handler.dart';
import '../model/store.dart';
import '../model/track.dart';
import '../native.dart';
import 'theme.dart';

/// Keeps the home screen widget showing what plays. It only talks to Android when something it
/// shows has changed, because each update redraws the widget on the launcher.
class WidgetSync {
  WidgetSync(this.handler, this.store);

  final SeitifyHandler handler;
  final Store store;

  StreamSubscription<PlaybackState>? _states;
  String _last = '';
  int _turn = 0;

  void start() {
    handler.current.addListener(_push);
    store.addListener(_push);
    _states = handler.playbackState.distinct((a, b) => a.playing == b.playing).listen((_) => _push());
    _push();
  }

  void stop() {
    handler.current.removeListener(_push);
    store.removeListener(_push);
    _states?.cancel();
  }

  Future<String> _cover(Track track) async {
    try {
      if (track.thumbnail != null) return (await DefaultCacheManager().getSingleFile(track.thumbnail!)).path;
      if (!track.isOnline) return await Native.artwork(track.uri, track.id) ?? '';
    } on Object catch (e) {
      debugPrint('No cover for the widget: $e');
    }
    return '';
  }

  Future<void> _push() async {
    final track = handler.current.value;
    final playing = handler.playbackState.value.playing;
    final dark = WidgetsBinding.instance.platformDispatcher.platformBrightness == Brightness.dark;
    final palette = (dark ? Palette.dark : Palette.light).withAccent(accentFor(store.accent));
    final key = '${track?.id}|$playing|${store.accent}|$dark';
    if (key == _last) return;
    _last = key;
    final turn = ++_turn;
    final art = track == null ? '' : await _cover(track);
    // A newer change may have arrived while the cover was loading.
    if (turn != _turn) return;
    try {
      await Native.updateWidget({
        'title': track?.title ?? '',
        'artist': track?.artist ?? '',
        'art': art,
        'playing': playing,
        'accent': palette.accent.toARGB32(),
        'onAccent': palette.onAccent.toARGB32(),
      });
    } on Object catch (e) {
      debugPrint('Widget update failed: $e');
    }
  }
}
