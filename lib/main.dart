import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import 'audio/handler.dart';
import 'model/library.dart';
import 'model/store.dart';
import 'net/downloads.dart';
import 'net/online.dart';
import 'ui/shell.dart';
import 'ui/theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: Brightness.light,
    systemNavigationBarColor: Palette.background,
    systemNavigationBarIconBrightness: Brightness.light,
  ));
  final store = Store();
  await store.load();
  final online = Online(store);
  final handler = await AudioService.init(
    builder: () => SeitifyHandler(store, online),
    config: const AudioServiceConfig(
      androidNotificationChannelId: 'com.seita.seitify.playback',
      androidNotificationChannelName: 'Playback',
      androidNotificationIcon: 'drawable/ic_stat_seitify',
      // Keeps the service in the foreground while paused, so resuming from the
      // notification is never blocked by Android's background-start limits.
      androidStopForegroundOnPause: false,
    ),
  );
  final library = Library(() => store.minSeconds);
  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: store),
        ChangeNotifierProvider.value(value: library),
        ChangeNotifierProvider(create: (_) => Downloads(library)),
        Provider.value(value: online),
        Provider.value(value: handler),
      ],
      child: const SeitifyApp(),
    ),
  );
}

class SeitifyApp extends StatelessWidget {
  const SeitifyApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'Seitify',
        debugShowCheckedModeBanner: false,
        theme: seitifyTheme(),
        home: const Shell(),
      );
}
