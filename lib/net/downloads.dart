import 'dart:async';

import 'package:flutter/foundation.dart';

import '../model/library.dart';
import '../native.dart';

class DownloadItem {
  const DownloadItem(this.data);

  final Map<String, dynamic> data;

  String get id => data['id'] as String;
  String get url => data['url'] as String;
  String get label => data['label'] as String;
  String get title => data['title'] as String;
  String get thumbnail => data['thumbnail'] as String;
  String get status => data['status'] as String;
  String get stage => data['stage'] as String;
  double get progress => (data['progress'] as num).toDouble() / 100;
  String? get error => data['error'] as String?;
  int get saved => data['saved'] as int;

  bool get isActive => status == 'queued' || status == 'running';
}

/// Mirrors the native download queue and rescans the library as files arrive.
class Downloads extends ChangeNotifier {
  Downloads(this.library);

  final Library library;
  List<DownloadItem> items = [];
  final _finished = <String>{};
  StreamSubscription<void>? _sub;

  void start() {
    _sub = Native.downloads().listen((list) {
      items = list.map(DownloadItem.new).toList().reversed.toList();
      var fresh = false;
      for (final item in items) {
        if (item.status == 'done' && _finished.add(item.id)) fresh = true;
      }
      if (fresh && library.permission) library.refresh();
      notifyListeners();
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }
}
