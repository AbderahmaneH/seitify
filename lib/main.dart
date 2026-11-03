import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import 'audio/handler.dart';
import 'model/library.dart';
import 'model/store.dart';
import 'net/downloads.dart';
import 'net/online.dart';
import 'native.dart';
import 'ui/intro.dart';
import 'ui/motion.dart';
import 'ui/shell.dart';
import 'ui/theme.dart';
import 'ui/widget_sync.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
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
  WidgetSync(handler, store).start();
  Native.setUpdateChannel(store.engineChannel).catchError((Object e) => debugPrint('Channel not set: $e'));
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
  Widget build(BuildContext context) {
    final accent = accentFor(context.select<Store, String>((s) => s.accent));
    final calm = context.select<Store, bool>((s) => s.reduceMotion);
    Haptics.enabled = context.select<Store, bool>((s) => s.haptics);
    return MaterialApp(
      title: 'Seitify',
      debugShowCheckedModeBanner: false,
      theme: seitifyTheme(Palette.light.withAccent(accent)),
      darkTheme: seitifyTheme(Palette.dark.withAccent(accent)),
      themeMode: context.select<Store, ThemeMode>((s) => s.themeMode),
      themeAnimationDuration: const Duration(milliseconds: 420),
      themeAnimationCurve: Curves.easeInOut,
      builder: (context, child) {
        final c = context.colors;
        final icons = c.isDark ? Brightness.light : Brightness.dark;
        return AnnotatedRegion<SystemUiOverlayStyle>(
          value: SystemUiOverlayStyle(
            statusBarColor: Colors.transparent,
            statusBarIconBrightness: icons,
            systemNavigationBarColor: c.background,
            systemNavigationBarIconBrightness: icons,
          ),
          // Screens shrink back during page changes, and this is what shows around them.
          child: ColoredBox(
            color: c.background,
            // "Reduce motion" works through the same switch as Android's own setting, so
            // every animation that respects one respects both.
            child: MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(disableAnimations: MediaQuery.disableAnimationsOf(context) || calm),
              child: child!,
            ),
          ),
        );
      },
      home: const Intro(child: Shell()),
    );
  }
}
