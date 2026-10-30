import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../model/library.dart';
import '../model/store.dart';
import '../native.dart';
import 'theme.dart';
import 'widgets.dart';

const _qualities = {
  'saver': 'Data saver · about 22 MB per hour',
  'normal': 'Normal · about 58 MB per hour',
  'high': 'High · about 75 MB per hour',
};

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late Future<String> _version = Native.engineVersion();
  bool _updating = false;

  Future<void> _update() async {
    setState(() => _updating = true);
    try {
      final result = await Native.updateEngine();
      if (mounted) {
        showMessage(context, result == 'DONE' ? 'Updated' : 'Already up to date');
      }
    } on Object catch (e) {
      if (mounted) showMessage(context, 'Update failed. ${errorText(e)}');
    }
    if (mounted) {
      setState(() {
        _updating = false;
        _version = Native.engineVersion();
      });
    }
  }

  Future<T?> _pick<T>(String title, Map<T, String> options, T selected) => showModalBottomSheet<T>(
        context: context,
        builder: (sheet) => SafeArea(
          child: Wrap(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
                child: Text(title, style: Styles.section),
              ),
              for (final entry in options.entries)
                ListTile(
                  title: Text(entry.value),
                  trailing: entry.key == selected
                      ? const Icon(Icons.check_rounded, color: Palette.accent)
                      : null,
                  onTap: () => Navigator.pop(sheet, entry.key),
                ),
            ],
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final store = context.watch<Store>();
    final library = context.read<Library>();
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(
        children: [
          const _Section('Streaming'),
          ListTile(
            leading: const Icon(Icons.wifi_rounded),
            title: const Text('Quality on Wi-Fi'),
            subtitle: Text(_qualities[store.qualityWifi]!),
            onTap: () async {
              final q = await _pick('Quality on Wi-Fi', _qualities, store.qualityWifi);
              if (q != null) store.update((s) => s.qualityWifi = q);
            },
          ),
          ListTile(
            leading: const Icon(Icons.signal_cellular_alt_rounded),
            title: const Text('Quality on mobile data'),
            subtitle: Text(_qualities[store.qualityMobile]!),
            onTap: () async {
              final q = await _pick('Quality on mobile data', _qualities, store.qualityMobile);
              if (q != null) store.update((s) => s.qualityMobile = q);
            },
          ),
          const _Section('Downloads'),
          ListTile(
            leading: const Icon(Icons.audio_file_outlined),
            title: const Text('Default MP3 quality'),
            subtitle: Text('${store.mp3Bitrate} kbps'),
            onTap: () async {
              final v = await _pick('Default MP3 quality',
                  const {128: '128 kbps', 192: '192 kbps', 320: '320 kbps'}, store.mp3Bitrate);
              if (v != null) store.update((s) => s.mp3Bitrate = v);
            },
          ),
          ListTile(
            leading: const Icon(Icons.video_file_outlined),
            title: const Text('Default MP4 quality'),
            subtitle: Text('${store.mp4Height}p'),
            onTap: () async {
              final v = await _pick('Default MP4 quality',
                  const {360: '360p', 480: '480p', 720: '720p', 1080: '1080p'}, store.mp4Height);
              if (v != null) store.update((s) => s.mp4Height = v);
            },
          ),
          const _Section('Library'),
          ListTile(
            leading: const Icon(Icons.timer_outlined),
            title: const Text('Hide files shorter than'),
            subtitle: Text('${store.minSeconds} seconds'),
            onTap: () async {
              final v = await _pick(
                'Hide files shorter than',
                const {0: 'Show everything', 15: '15 seconds', 30: '30 seconds', 60: '1 minute'},
                store.minSeconds,
              );
              if (v != null) {
                store.update((s) => s.minSeconds = v);
                if (library.permission) await library.refresh();
              }
            },
          ),
          ListTile(
            leading: const Icon(Icons.history_rounded),
            title: const Text('Clear listening history'),
            onTap: () {
              store.clearHistory();
              showMessage(context, 'History cleared');
            },
          ),
          const _Section('Online engine'),
          FutureBuilder(
            future: _version,
            builder: (context, snap) => ListTile(
              leading: const Icon(Icons.memory_rounded),
              title: const Text('yt-dlp'),
              subtitle: Text(snap.data ?? 'Starting'),
              trailing: _updating
                  ? const SizedBox.square(
                      dimension: 22, child: CircularProgressIndicator(strokeWidth: 2.5))
                  : TextButton(onPressed: _update, child: const Text('Update')),
            ),
          ),
          const Padding(
            padding: EdgeInsets.fromLTRB(20, 4, 20, 24),
            child: Text(
              'Saving links uses yt-dlp, and online songs fall back to it. It updates itself '
              'once a day. If songs or downloads stop working, tap Update.',
              style: TextStyle(color: Palette.muted, fontSize: 13, height: 1.4),
            ),
          ),
        ],
      ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 24, 20, 6),
        child: Text(text, style: Styles.section),
      );
}
