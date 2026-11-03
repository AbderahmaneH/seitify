import 'dart:async';
import 'dart:math';

import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';

import '../model/store.dart';
import '../model/track.dart';
import '../native.dart';
import '../net/online.dart';

/// Owns the queue and the player, and keeps the notification and lock screen in step.
///
/// The player only ever holds the current track. Online tracks have no URL until they are
/// about to play, because looking one up takes seconds and the links expire.
class SeitifyHandler extends BaseAudioHandler with SeekHandler {
  SeitifyHandler(this.store, this.online) {
    _player = AudioPlayer(
      useProxyForRequestHeaders: false,
      audioPipeline: AudioPipeline(androidAudioEffects: [equalizer, loudness]),
      // Audio buffered past this is wasted data when a song gets skipped.
      audioLoadConfiguration: const AudioLoadConfiguration(
        androidLoadControl: AndroidLoadControl(
          minBufferDuration: Duration(seconds: 20),
          maxBufferDuration: Duration(seconds: 45),
          prioritizeTimeOverSizeThresholds: true,
        ),
      ),
    );
    _player.playbackEventStream.listen((_) => _broadcast(), onError: _onStreamError);
    _player.playingStream.listen((_) => _broadcast());
    _player.processingStateStream.listen((state) {
      if (state == ProcessingState.completed) _advance(auto: true);
    });
    _player.positionStream.listen(_onPosition);
    _player.durationStream.listen(_onDuration);
    AudioSession.instance.then((s) => s.configure(const AudioSessionConfiguration.music()));
    store.addListener(_applySettings);
    _restore();
  }

  /// Gain added by "Make quiet songs louder", in decibels. A limiter keeps loud songs from clipping.
  static const _boostGain = 5.0;

  bool _skipSilence = false;

  void _applySettings() {
    if (store.skipSilence != _skipSilence) {
      _skipSilence = store.skipSilence;
      unawaited(_player.setSkipSilenceEnabled(_skipSilence).catchError((Object e) {
        debugPrint('Skip silence unavailable: $e');
      }));
    }
    if (_loaded) unawaited(_applyLoudness());
  }

  Future<void> _applyLoudness() async {
    try {
      await loudness.setTargetGain(_boostGain);
      await loudness.setEnabled(store.boost);
    } on Object catch (e) {
      debugPrint('Loudness unavailable: $e');
    }
  }

  static const _prepareBefore = Duration(seconds: 20);
  static const _maxConsecutiveErrors = 3;

  final Store store;
  final Online online;
  final equalizer = AndroidEqualizer();
  final loudness = AndroidLoudnessEnhancer();
  late final AudioPlayer _player;

  final current = ValueNotifier<Track?>(null);
  final tracks = ValueNotifier<List<Track>>(const []);
  final message = ValueNotifier<String?>(null);
  final streamLabel = ValueNotifier<String?>(null);
  final sleepAt = ValueNotifier<DateTime?>(null);

  /// Stop when the current song ends, the gentlest sleep timer.
  final sleepAtEnd = ValueNotifier<bool>(false);

  List<Track> _queue = [];
  List<Track>? _unshuffled;
  int _index = 0;
  var _repeat = AudioServiceRepeatMode.none;
  var _shuffle = AudioServiceShuffleMode.none;

  int _loadToken = 0;
  bool _resolving = false;
  bool _loaded = false;
  bool _retriedStream = false;
  int _errors = 0;
  Duration _resumeAt = Duration.zero;
  bool _prepared = false;
  DateTime _lastSave = DateTime(0);
  Timer? _sleepTimer;

  Stream<Duration> get positionStream => _player.positionStream;
  Stream<Duration?> get durationStream => _player.durationStream;
  Stream<Duration> get bufferedStream => _player.bufferedPositionStream;
  Stream<double> get speedStream => _player.speedStream;
  Duration get position => _player.position;
  int get index => _index;
  bool get isLoaded => _loaded;

  void _restore() {
    final session = store.session;
    if (session == null) return;
    _queue = [...session.queue];
    _index = session.index;
    _resumeAt = session.position;
    tracks.value = _queue;
    current.value = _queue[_index];
    _publishItem(_queue[_index]);
    _broadcast();
  }

  /// Replaces the queue. With [shuffle], everything after the first track is shuffled.
  /// Replaces the queue. [start] begins part way in, used when a video carries on as audio.
  Future<void> playTracks(
    List<Track> list, {
    int index = 0,
    bool shuffle = false,
    Duration start = Duration.zero,
  }) async {
    if (list.isEmpty) return;
    _unshuffled = null;
    _queue = [...list];
    _index = index;
    if (shuffle) {
      if (index == 0) _index = Random().nextInt(_queue.length);
      _setShuffleOn();
    } else if (_shuffle == AudioServiceShuffleMode.all) {
      _setShuffleOn();
    }
    tracks.value = [..._queue];
    await _load(_index, position: start);
  }

  void _setShuffleOn() {
    _unshuffled = [..._queue];
    final first = _queue[_index];
    _queue = ([..._queue]..removeAt(_index))..shuffle();
    _queue.insert(0, first);
    _index = 0;
    _shuffle = AudioServiceShuffleMode.all;
  }

  Future<void> playNext(Track t) => _insert(_index + 1, t);

  Future<void> addToQueue(Track t) => _insert(_queue.length, t);

  Future<void> _insert(int at, Track t) async {
    final wasEmpty = _queue.isEmpty;
    _queue.insert(at.clamp(0, _queue.length), t);
    _unshuffled?.add(t);
    tracks.value = [..._queue];
    _prepared = false;
    if (wasEmpty) await _load(0);
  }

  Future<void> removeAt(int i) async {
    if (i == _index) return;
    final t = _queue.removeAt(i);
    _unshuffled?.remove(t);
    if (i < _index) _index--;
    _prepared = false;
    tracks.value = [..._queue];
    _saveSession();
  }

  void moveItem(int from, int to) {
    final playing = _queue[_index];
    _queue.insert(to, _queue.removeAt(from));
    _index = _queue.indexOf(playing);
    _prepared = false;
    tracks.value = [..._queue];
    _broadcast();
    _saveSession();
  }

  Future<void> jumpTo(int i) => _load(i);

  Future<void> _load(int index, {Duration position = Duration.zero}) async {
    if (index < 0 || index >= _queue.length) return;
    final token = ++_loadToken;
    final track = _queue[index];
    _index = index;
    _loaded = false;
    _prepared = false;
    _retriedStream = false;
    _resumeAt = position;
    current.value = track;
    streamLabel.value = null;
    _publishItem(track);
    _resolving = true;
    _broadcast();
    await _open(track, token, position);
  }

  Future<void> _open(Track track, int token, Duration position) async {
    try {
      await _player.stop();
      final AudioSource source;
      if (track.isOnline) {
        final stream = await online.resolve(track);
        if (token != _loadToken) return;
        streamLabel.value = stream.label;
        source = AudioSource.uri(Uri.parse(stream.url), headers: stream.headers);
      } else {
        source = AudioSource.uri(Uri.parse(track.uri));
      }
      await _player.setAudioSource(source, initialPosition: position);
      if (token != _loadToken) return;
      _loaded = true;
      _errors = 0;
      _resolving = false;
      unawaited(_player.play());
      unawaited(_applyEqualizer());
      unawaited(_applyLoudness());
      store.addHistory(track);
      _saveSession();
    } on PlayerInterruptedException {
      return;
    } on Object catch (e) {
      if (token == _loadToken) await _onTrackFailed(track, e);
    }
  }

  /// Links can die while paused for hours or if the network changes, so one fresh lookup comes first.
  Future<void> _onTrackFailed(Track track, Object error) async {
    debugPrint('Playback failed for ${track.title}: $error');
    if (track.isOnline && !_retriedStream && error is! OfflineException) {
      _retriedStream = true;
      online.forget(track);
      await _open(track, _loadToken, _resumeAt);
      return;
    }
    _resolving = false;
    _errors++;
    message.value = track.isOnline
        ? 'Could not play "${track.title}": ${errorText(error)}'
        : 'Could not play "${track.title}"';
    if (_errors < _maxConsecutiveErrors && _index + 1 < _queue.length) {
      await _load(_index + 1);
    } else {
      _broadcast();
    }
  }

  void _onStreamError(Object error, StackTrace _) {
    final track = current.value;
    if (track == null || _resolving) return;
    _resumeAt = _player.position;
    _loaded = false;
    _resolving = true;
    _onTrackFailed(track, error);
  }

  void _onPosition(Duration position) {
    if (!_loaded) return;
    final now = DateTime.now();
    if (now.difference(_lastSave).inSeconds >= 5) {
      _lastSave = now;
      _saveSession();
    }
    final duration = _player.duration;
    if (_prepared || duration == null || duration - position > _prepareBefore) return;
    _prepared = true;
    final next = _index + 1;
    if (next < _queue.length) {
      online.prepare(_queue[next]);
    } else if (_repeat == AudioServiceRepeatMode.all && _queue.isNotEmpty) {
      online.prepare(_queue.first);
    }
  }

  void _onDuration(Duration? duration) {
    final item = mediaItem.value;
    if (duration != null && item != null && item.duration != duration) {
      mediaItem.add(item.copyWith(duration: duration));
    }
  }

  void _saveSession() {
    if (_queue.isNotEmpty) store.saveSession(_queue, _index, _player.position);
  }

  void _publishItem(Track t) {
    Uri? art = t.thumbnail == null ? null : Uri.parse(t.thumbnail!);
    final item = MediaItem(
      id: t.id,
      title: t.title,
      artist: t.artist,
      album: t.album,
      duration: t.duration > Duration.zero ? t.duration : null,
      artUri: art,
    );
    mediaItem.add(item);
    if (t.isOnline) return;
    Native.artwork(t.uri, t.id).then((path) {
      if (path != null && current.value == t) {
        mediaItem.add(mediaItem.value?.copyWith(artUri: Uri.file(path)) ?? item);
      }
    });
  }

  Future<void> _advance({bool auto = false}) async {
    if (_queue.isEmpty) return;
    if (auto && sleepAtEnd.value) {
      sleepAtEnd.value = false;
      await _player.pause();
      return;
    }
    var next = _index + 1;
    if (next >= _queue.length && auto && _repeat == AudioServiceRepeatMode.none && await _extendQueue()) {
      next = _index + 1;
    }
    if (next >= _queue.length) {
      if (_repeat == AudioServiceRepeatMode.all) {
        next = 0;
      } else if (auto) {
        await _player.pause();
        await _player.seek(Duration.zero);
        return;
      } else {
        return;
      }
    }
    await _load(next);
  }

  /// When the queue runs out, adds songs like the last one. Only online songs have neighbours.
  Future<bool> _extendQueue() async {
    final last = _queue.last;
    if (!store.autoplay || !last.isYouTube) return false;
    try {
      final known = _queue.map((t) => t.id).toSet();
      final more = (await online.radio(last)).where((t) => !known.contains(t.id)).toList();
      if (more.isEmpty) return false;
      _queue.addAll(more);
      _unshuffled?.addAll(more);
      tracks.value = [..._queue];
      return true;
    } on Object catch (e) {
      debugPrint('Autoplay found nothing: $e');
      return false;
    }
  }

  @override
  Future<void> play() async {
    if (_loaded) {
      unawaited(_player.play());
    } else if (_queue.isNotEmpty) {
      await _load(_index, position: _resumeAt);
    }
  }

  @override
  Future<void> pause() => _player.pause();

  @override
  Future<void> seek(Duration position) => _player.seek(position);

  @override
  Future<void> skipToNext() => _advance();

  @override
  Future<void> skipToPrevious() async {
    if (_player.position.inSeconds >= 3 || _index == 0) {
      await _player.seek(Duration.zero);
    } else {
      await _load(_index - 1);
    }
  }

  @override
  Future<void> skipToQueueItem(int index) => _load(index);

  @override
  Future<void> setRepeatMode(AudioServiceRepeatMode repeatMode) async {
    _repeat = repeatMode;
    await _player.setLoopMode(
        repeatMode == AudioServiceRepeatMode.one ? LoopMode.one : LoopMode.off);
    _prepared = false;
    _broadcast();
  }

  @override
  Future<void> setShuffleMode(AudioServiceShuffleMode shuffleMode) async {
    if (_queue.isEmpty) return;
    if (shuffleMode == AudioServiceShuffleMode.none) {
      final playing = _queue[_index];
      if (_unshuffled != null) _queue = _unshuffled!;
      _unshuffled = null;
      _index = _queue.indexOf(playing);
      _shuffle = AudioServiceShuffleMode.none;
    } else {
      _setShuffleOn();
    }
    _prepared = false;
    tracks.value = [..._queue];
    _broadcast();
  }

  @override
  Future<void> setSpeed(double speed) => _player.setSpeed(speed);

  @override
  Future<void> stop() async {
    _loadToken++;
    _loaded = false;
    _resumeAt = _player.position;
    _resolving = false;
    _saveSession();
    await _player.stop();
    await super.stop();
  }

  void setSleepTimer(Duration? duration) {
    _sleepTimer?.cancel();
    sleepAtEnd.value = false;
    if (duration == null) {
      sleepAt.value = null;
      return;
    }
    sleepAt.value = DateTime.now().add(duration);
    _sleepTimer = Timer(duration, () {
      sleepAt.value = null;
      pause();
    });
  }

  Future<void> setEqualizerEnabled(bool enabled) async {
    store.update((s) => s.eqEnabled = enabled);
    await equalizer.setEnabled(enabled);
  }

  /// Gains are saved as a list and can only be applied once a track has opened the audio session.
  Future<void> _applyEqualizer() async {
    try {
      await equalizer.setEnabled(store.eqEnabled);
      if (store.eqGains.isEmpty) return;
      final bands = (await equalizer.parameters).bands;
      for (var i = 0; i < bands.length && i < store.eqGains.length; i++) {
        await bands[i].setGain(store.eqGains[i]);
      }
    } on Object catch (e) {
      // Some devices have no equalizer; music should still play.
      debugPrint('Equalizer unavailable: $e');
    }
  }

  void _broadcast() {
    final playing = _player.playing || _resolving;
    final state = _resolving
        ? AudioProcessingState.loading
        : const {
            ProcessingState.idle: AudioProcessingState.ready,
            ProcessingState.loading: AudioProcessingState.loading,
            ProcessingState.buffering: AudioProcessingState.buffering,
            ProcessingState.ready: AudioProcessingState.ready,
            ProcessingState.completed: AudioProcessingState.completed,
          }[_player.processingState]!;
    playbackState.add(playbackState.value.copyWith(
      controls: [
        MediaControl.skipToPrevious,
        if (playing) MediaControl.pause else MediaControl.play,
        MediaControl.skipToNext,
        MediaControl.stop,
      ],
      systemActions: const {
        MediaAction.seek,
        MediaAction.seekForward,
        MediaAction.seekBackward,
      },
      androidCompactActionIndices: const [0, 1, 2],
      // Staying "playing" while a URL resolves keeps the service alive in the background.
      playing: playing,
      processingState: state,
      updatePosition: _loaded ? _player.position : _resumeAt,
      bufferedPosition: _player.bufferedPosition,
      speed: _player.speed,
      queueIndex: _index,
      repeatMode: _repeat,
      shuffleMode: _shuffle,
    ));
  }
}
