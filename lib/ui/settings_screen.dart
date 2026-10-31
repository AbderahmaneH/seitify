import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../model/library.dart';
import '../model/store.dart';
import '../native.dart';
import 'motion.dart';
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
                child: Text(title, style: sheet.styles.section),
              ),
              for (final entry in options.entries)
                ListTile(
                  title: Text(entry.value),
                  trailing: entry.key == selected
                      ? Icon(Icons.check_rounded, color: sheet.colors.accent)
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
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          const _Section('Appearance'),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 0),
            child: Row(
              children: [
                for (final (i, choice) in const [
                  ('system', 'System'),
                  ('light', 'Light'),
                  ('dark', 'Dark'),
                ].indexed) ...[
                  if (i > 0) const SizedBox(width: 12),
                  Expanded(
                    child: _ThemeChoice(
                      value: choice.$1,
                      label: choice.$2,
                      selected: store.theme == choice.$1,
                      onTap: () => store.update((s) => s.theme = choice.$1),
                    ),
                  ),
                ],
              ],
            ),
          ),
          const _Section('Streaming'),
          _Card(
            children: [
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
            ],
          ),
          const _Section('Downloads'),
          _Card(
            children: [
              ListTile(
                leading: const Icon(Icons.audio_file_rounded),
                title: const Text('Default MP3 quality'),
                subtitle: Text('${store.mp3Bitrate} kbps'),
                onTap: () async {
                  final v = await _pick('Default MP3 quality',
                      const {128: '128 kbps', 192: '192 kbps', 320: '320 kbps'}, store.mp3Bitrate);
                  if (v != null) store.update((s) => s.mp3Bitrate = v);
                },
              ),
              ListTile(
                leading: const Icon(Icons.video_file_rounded),
                title: const Text('Default MP4 quality'),
                subtitle: Text('${store.mp4Height}p'),
                onTap: () async {
                  final v = await _pick('Default MP4 quality',
                      const {360: '360p', 480: '480p', 720: '720p', 1080: '1080p'}, store.mp4Height);
                  if (v != null) store.update((s) => s.mp4Height = v);
                },
              ),
            ],
          ),
          const _Section('Library'),
          _Card(
            children: [
              ListTile(
                leading: const Icon(Icons.timer_rounded),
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
            ],
          ),
          const _Section('Online engine'),
          _Card(
            children: [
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
            ],
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 10, 20, 0),
            child: Text(
              'Saving links uses yt-dlp, and online songs fall back to it. It updates itself '
              'once a day. If songs or downloads stop working, tap Update.',
              style: context.styles.note,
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
        padding: const EdgeInsets.fromLTRB(20, 24, 20, 8),
        child: Text(text, style: context.styles.section),
      );
}

class _Card extends StatelessWidget {
  const _Card({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Material(
        color: c.surface,
        borderRadius: BorderRadius.circular(16),
        clipBehavior: Clip.antiAlias,
        child: ListTileTheme.merge(
          contentPadding: const EdgeInsets.symmetric(horizontal: 16),
          child: Column(
            children: [
              for (final (i, child) in children.indexed) ...[
                if (i > 0) Divider(indent: 56, color: c.line),
                child,
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// A tiny phone drawn in the colours of each choice, so the options show what they do.
class _ThemeChoice extends StatelessWidget {
  const _ThemeChoice({
    required this.value,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String value;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final preview = switch (value) {
      'light' => const _MiniPhone(Palette.light),
      'dark' => const _MiniPhone(Palette.dark),
      _ => const Stack(
          fit: StackFit.expand,
          children: [
            _MiniPhone(Palette.light),
            ClipPath(clipper: _Diagonal(), child: _MiniPhone(Palette.dark)),
          ],
        ),
    };
    return Pressable(
      onTap: onTap,
      child: Column(
        children: [
          AnimatedContainer(
            duration: Motion.medium,
            curve: Curves.easeOutCubic,
            height: 118,
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(17),
              border: Border.all(color: selected ? c.accent : c.line, width: selected ? 2.5 : 1),
            ),
            child: ClipRRect(borderRadius: BorderRadius.circular(12), child: preview),
          ),
          const SizedBox(height: 8),
          AnimatedDefaultTextStyle(
            duration: Motion.quick,
            style: TextStyle(
              fontFamily: Fonts.text,
              fontSize: 13,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              color: selected ? c.text : c.muted,
            ),
            child: Text(label),
          ),
        ],
      ),
    );
  }
}

class _Diagonal extends CustomClipper<Path> {
  const _Diagonal();

  @override
  Path getClip(Size size) => Path()
    ..moveTo(size.width, 0)
    ..lineTo(size.width, size.height)
    ..lineTo(0, size.height)
    ..close();

  @override
  bool shouldReclip(_Diagonal old) => false;
}

class _MiniPhone extends StatelessWidget {
  const _MiniPhone(this.p);

  final Palette p;

  Widget _bar(double width, Color color) => Container(
        width: width,
        height: 5,
        decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(3)),
      );

  @override
  Widget build(BuildContext context) => ColoredBox(
        color: p.background,
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _bar(40, p.text),
              const SizedBox(height: 8),
              Row(
                children: [
                  Container(
                    width: 26,
                    height: 26,
                    decoration: BoxDecoration(color: p.accent, borderRadius: BorderRadius.circular(6)),
                  ),
                  const SizedBox(width: 6),
                  Container(
                    width: 26,
                    height: 26,
                    decoration: BoxDecoration(color: p.raised, borderRadius: BorderRadius.circular(6)),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              _bar(46, p.muted),
              const SizedBox(height: 5),
              _bar(30, p.muted),
            ],
          ),
        ),
      );
}
