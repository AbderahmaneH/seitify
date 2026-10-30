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

  static Future<Map<String, dynamic>> probe(String url) async =>
      (await _channel.invokeMapMethod<String, dynamic>('probe', {'url': url}))!;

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
      });

  static Future<void> cancelDownload(String id) =>
      _channel.invokeMethod('cancelDownload', {'id': id});

  static Future<void> clearDownload(String id) =>
      _channel.invokeMethod('clearDownload', {'id': id});

  static Stream<List<Map<String, dynamic>>> downloads() => _downloads
      .receiveBroadcastStream()
      .map((list) => (list as List).map((e) => (e as Map).cast<String, dynamic>()).toList());

  static Future<String?> takeShare() => _channel.invokeMethod<String>('takeShare');

  /// Links shared to the app while it is already running.
  static void onShared(void Function(String url) handler) {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'shared') handler(call.arguments as String);
    });
  }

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
