import 'dart:async';

import 'package:flutter/services.dart';

import 'net/formats.dart';

/// Thrown instead of starting yt-dlp, which would spend half a minute on retries first.
class OfflineException implements Exception {
  const OfflineException();
}

/// Dart side of android/.../Bridge.kt.
class Native {
  static const _channel = MethodChannel('seitify/native');
  static const _downloads = EventChannel('seitify/downloads');

  static Future<bool> hasMediaPermission() async =>
      await _channel.invokeMethod<bool>('hasMediaPermission') ?? false;

  static Future<bool> requestMediaPermission() async =>
      await _channel.invokeMethod<bool>('requestMediaPermission') ?? false;

  static Future<List<Map<String, dynamic>>> scanLibrary(int minSeconds) =>
      _list('scanLibrary', {'minSeconds': minSeconds});

  static Future<String?> artwork(String uri, String id) =>
      _channel.invokeMethod<String>('artwork', {'uri': uri, 'id': id});

  static Future<bool> isMetered() async =>
      await _channel.invokeMethod<bool>('isMetered') ?? false;

  static Future<bool> isOnline() async =>
      await _channel.invokeMethod<bool>('isOnline') ?? true;

  /// Starts python and refreshes yt-dlp so the first search or play is not the slow one.
  static Future<void> warm() => _channel.invokeMethod('warm');

  static Future<String> engineVersion() async =>
      await _channel.invokeMethod<String>('engineVersion') ?? 'unknown';

  static Future<String> updateEngine() async =>
      await _channel.invokeMethod<String>('updateEngine') ?? 'UNKNOWN';

  static Future<Map<String, dynamic>> resolve(String url, String quality) async =>
      (await _channel.invokeMapMethod<String, dynamic>(
          'resolve', {'url': url, 'quality': quality}))!;

  static Future<Map<String, dynamic>> probe(String url, {Map<String, String> access = const {}}) async =>
      (await _channel.invokeMapMethod<String, dynamic>('probe', {'url': url, 'access': access}))!;

  /// One stream with picture and sound, for the video player.
  static Future<Map<String, dynamic>> resolveVideo(
    String url, {
    required int height,
    Map<String, String> access = const {},
  }) async =>
      (await _channel.invokeMapMethod<String, dynamic>(
          'resolveVideo', {'url': url, 'height': height, 'access': access}))!;

  static Future<void> updateWidget(Map<String, Object?> state) => _channel.invokeMethod('updateWidget', state);

  static Future<bool> pinWidget(String kind) async =>
      await _channel.invokeMethod<bool>('pinWidget', {'kind': kind}) ?? false;

  /// Draws a home screen widget to a picture, using the same layout the launcher shows.
  static Future<String?> renderWidget(String kind, {required int width, required int height}) =>
      _channel.invokeMethod<String>('renderWidget', {'kind': kind, 'width': width, 'height': height});

  /// Lets the video shrink into a floating window when the app is left. Null turns it off.
  static Future<void> setAutoPip(Size? aspect) => _channel.invokeMethod('setAutoPip', _aspect(aspect));

  static Future<bool> enterPip(Size aspect) async =>
      await _channel.invokeMethod<bool>('enterPip', _aspect(aspect)) ?? false;

  static Map<String, int>? _aspect(Size? size) => size == null || size.isEmpty
      ? null
      : {'width': size.width.round(), 'height': size.height.round()};

  /// Opens the in-app browser. Returns what the user picked there, or null.
  static Future<Map<String, dynamic>?> openBrowser({String? url, required Map<String, int> colors}) =>
      _channel.invokeMapMethod<String, dynamic>('openBrowser', {'url': url, ...colors});

  /// Writes a backup to Downloads/Seitify and returns where it went.
  static Future<String> saveBackup(String name, String json) async =>
      await _channel.invokeMethod<String>('saveBackup', {'name': name, 'json': json}) ?? '';

  /// Lets the user choose a backup file, and returns its text.
  static Future<String?> pickBackup() => _channel.invokeMethod<String>('pickBackup');

  static Future<void> setUpdateChannel(String channel) =>
      _channel.invokeMethod('setUpdateChannel', {'channel': channel});

  static Future<String?> takeAction() => _channel.invokeMethod<String>('takeAction');

  /// Stops the screen from dimming while a video plays.
  static Future<void> keepScreenOn(bool on) => _channel.invokeMethod('keepScreenOn', {'on': on});

  static Future<List<Map<String, dynamic>>> search(String query, int limit) =>
      _list('search', {'query': query, 'limit': limit});

  static Future<List<Map<String, dynamic>>> radio(String id) => _list('radio', {'id': id});

  static Future<void> download({
    required String url,
    required DownloadSpec spec,
    required String title,
    String thumbnail = '',
    String infoFile = '',
    bool playlist = false,
    Map<String, String> access = const {},
  }) =>
      _channel.invokeMethod('download', {
        'url': url,
        'kind': spec.kind,
        'label': spec.label,
        'quality': spec.quality,
        'selector': spec.selector,
        'convert': spec.convert,
        'title': title,
        'thumbnail': thumbnail,
        'infoFile': infoFile,
        'playlist': playlist,
        'access': access,
      });

  static Future<void> cancelDownload(String id) =>
      _channel.invokeMethod('cancelDownload', {'id': id});

  static Future<void> clearDownload(String id) =>
      _channel.invokeMethod('clearDownload', {'id': id});

  static Stream<List<Map<String, dynamic>>> downloads() => _downloads
      .receiveBroadcastStream()
      .map((list) => (list as List).map((e) => (e as Map).cast<String, dynamic>()).toList());

  static Future<String?> takeShare() => _channel.invokeMethod<String>('takeShare');

  static final _listeners = <String, void Function(Object?)>{};

  /// Calls from the Android side: `shared` links, widget `action`s and `pip` changes.
  static void listen(String method, void Function(Object? argument) handler) {
    _listeners[method] = handler;
    _channel.setMethodCallHandler((call) async => _listeners[call.method]?.call(call.arguments));
  }

  /// Links shared to the app while it is already running.
  static void onShared(void Function(String url) handler) => listen('shared', (url) => handler(url! as String));

  static Future<List<Map<String, dynamic>>> _list(String method, Map<String, Object?> args) async {
    final list = await _channel.invokeListMethod<Map<dynamic, dynamic>>(method, args);
    return (list ?? []).map((e) => e.cast<String, dynamic>()).toList();
  }
}

/// The readable part of a failed native call.
String errorText(Object e) {
  if (e is OfflineException) return 'No internet connection.';
  if (e is TimeoutException) return 'The connection is too slow or offline.';
  return e is PlatformException ? e.message ?? e.code : '$e';
}
