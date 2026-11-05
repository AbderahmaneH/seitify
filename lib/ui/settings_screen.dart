import 'dart:io';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../model/library.dart';
import '../model/store.dart';
import '../native.dart';
import 'motion.dart';
import 'record.dart';
import 'theme.dart';
import 'widgets.dart';

const appVersion = '1.3.0';

const _qualities = {
  'saver': 'Data saver · about 22 MB per hour',
  'normal': 'Normal · about 58 MB per hour',
  'high': 'High · about 75 MB per hour',
};

const _saveFormats = {
  'MP3': 'MP3 · audio that plays everywhere',
  'M4A': 'M4A · audio as YouTube sends it, no converting',
  'OPUS': 'OPUS · the smallest audio files',
  'MP4': 'MP4 · video',
  'WEBM': 'WEBM · video, up to 4K',
};

Future<T?> _pick<T>(BuildContext context, String title, Map<T, String> options, T selected) =>
    showModalBottomSheet<T>(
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
                trailing: entry.key == selected ? Icon(Icons.check_rounded, color: sheet.colors.accent) : null,
                onTap: () => Navigator.pop(sheet, entry.key),
              ),
          ],
        ),
      ),
    );

/// Edits the name and greeting at the top of Home. Used from Home and from Settings.
Future<void> editGreeting(BuildContext context) => showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (_) => const _GreetingSheet(),
    );

class _GreetingSheet extends StatefulWidget {
  const _GreetingSheet();

  @override
  State<_GreetingSheet> createState() => _GreetingSheetState();
}

class _GreetingSheetState extends State<_GreetingSheet> {
  static const _ideas = ['Welcome back', 'Ready when you are', 'Turn it up', 'Let it play'];

  late final _name = TextEditingController(text: context.read<Store>().name);
  late final _own = TextEditingController(text: context.read<Store>().greeting);

  @override
  void dispose() {
    _name.dispose();
    _own.dispose();
    super.dispose();
  }

  void _save() {
    context.read<Store>().update((s) {
      s.name = _name.text.trim();
      s.greeting = _own.text.trim();
    });
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final styles = context.styles;
    final preview = greetingFor(DateTime.now(), name: _name.text, custom: _own.text);
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + MediaQuery.viewInsetsOf(context).bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Your greeting', style: styles.section),
          const SizedBox(height: 14),
          AnimatedSwitcher(
            duration: Motion.quick,
            child: Text(
              preview,
              key: ValueKey(preview),
              maxLines: 2,
              style: styles.screenTitle.copyWith(fontSize: 26),
            ),
          ),
          const SizedBox(height: 18),
          TextField(
            controller: _name,
            textCapitalization: TextCapitalization.words,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(labelText: 'Your name', prefixIcon: Icon(Icons.person_rounded)),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _own,
            textCapitalization: TextCapitalization.sentences,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              labelText: 'Your own words',
              hintText: 'Leave empty to follow the time of day',
              prefixIcon: const Icon(Icons.edit_rounded),
              suffixIcon: _own.text.isEmpty
                  ? null
                  : IconButton(
                      icon: const Icon(Icons.close_rounded, size: 20),
                      onPressed: () => setState(_own.clear),
                    ),
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              ActionChip(
                label: const Text('Time of day'),
                avatar: Icon(Icons.schedule_rounded, size: 18, color: c.muted),
                onPressed: () => setState(_own.clear),
              ),
              for (final idea in _ideas)
                ActionChip(
                  label: Text(idea),
                  onPressed: () => setState(() {
                    final name = _name.text.trim();
                    _own.text = name.isEmpty ? idea : '$idea, $name';
                  }),
                ),
            ],
          ),
          const SizedBox(height: 18),
          FilledButton(onPressed: _save, child: const Text('Save')),
        ],
      ),
    );
  }
}

class _Entry {
  const _Entry(this.icon, this.title, this.detail, this.page);

  final IconData icon;
  final String title;
  final String detail;
  final Widget Function() page;
}

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  static final _entries = [
    _Entry(Icons.palette_rounded, 'Appearance', 'Theme, colour, player and motion', () => const _AppearancePage()),
    _Entry(Icons.play_circle_rounded, 'Playback', 'Silence, loudness, autoplay and video', () => const _PlaybackPage()),
    _Entry(Icons.wifi_rounded, 'Streaming and data', 'Quality on Wi-Fi and mobile data', () => const _StreamingPage()),
    _Entry(Icons.download_rounded, 'Downloads', 'Formats, quality and yt-dlp', () => const _DownloadsPage()),
    _Entry(Icons.library_music_rounded, 'Library and search', 'Short files and history', () => const _LibraryPage()),
    _Entry(Icons.widgets_rounded, 'Home screen widgets', 'Now playing and shortcuts', () => const _WidgetsPage()),
    _Entry(Icons.shield_rounded, 'Backup', 'Keep likes and playlists safe', () => const _BackupPage()),
    _Entry(Icons.info_rounded, 'About', 'Version and licences', () => const _AboutPage()),
  ];

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final opened = DateTime.now();
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        children: [
          const _Profile(),
          const SizedBox(height: 18),
          for (final (i, entry) in _entries.indexed)
            Reveal(
              index: i,
              since: opened,
              child: Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Pressable(
                  scale: 0.98,
                  onTap: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => entry.page())),
                  child: Container(
                    padding: const EdgeInsets.fromLTRB(12, 12, 14, 12),
                    decoration: BoxDecoration(color: c.surface, borderRadius: BorderRadius.circular(16)),
                    child: Row(
                      children: [
                        Container(
                          width: 42,
                          height: 42,
                          decoration: BoxDecoration(
                            color: c.covers[i % c.covers.length],
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Icon(entry.icon, color: c.text, size: 22),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(entry.title, style: context.styles.rowTitle),
                              Text(entry.detail, style: context.styles.rowDetail),
                            ],
                          ),
                        ),
                        Icon(Icons.chevron_right_rounded, color: c.faint),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Who the app is for, and the greeting Home opens with.
class _Profile extends StatelessWidget {
  const _Profile();

  @override
  Widget build(BuildContext context) {
    final store = context.watch<Store>();
    final c = context.colors;
    final name = store.name.trim();
    return Pressable(
      scale: 0.98,
      onTap: () => editGreeting(context),
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(color: c.surface, borderRadius: BorderRadius.circular(20)),
        child: Row(
          children: [
            SizedBox(
              width: 72,
              height: 60,
              child: Stack(
                children: [
                  const Positioned(right: 0, top: 4, child: RecordDisc(size: 52)),
                  Container(
                    width: 60,
                    height: 60,
                    decoration: BoxDecoration(color: c.accent, borderRadius: BorderRadius.circular(14)),
                    alignment: Alignment.center,
                    child: Text(
                      name.isEmpty ? '♪' : name.characters.first.toUpperCase(),
                      style: TextStyle(
                        fontFamily: Fonts.display,
                        fontSize: 28,
                        fontWeight: FontWeight.w800,
                        color: c.onAccent,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(name.isEmpty ? 'Add your name' : name, style: context.styles.section),
                  const SizedBox(height: 2),
                  Text(
                    greetingFor(DateTime.now(), name: store.name, custom: store.greeting),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: context.styles.rowDetail,
                  ),
                ],
              ),
            ),
            Icon(Icons.edit_rounded, color: c.muted, size: 20),
          ],
        ),
      ),
    );
  }
}

class _Page extends StatelessWidget {
  const _Page({required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(title)),
        body: ListView(padding: const EdgeInsets.only(bottom: 28), children: children),
      );
}

class _Section extends StatelessWidget {
  const _Section(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 8),
        child: Text(text, style: context.styles.section.copyWith(fontSize: 16)),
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
                if (i > 0) Divider(indent: 16, endIndent: 16, color: c.line),
                child,
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _Note extends StatelessWidget {
  const _Note(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 10, 20, 0),
        child: Text(text, style: context.styles.note),
      );
}

SwitchListTile _toggle(
  BuildContext context,
  String title,
  String detail,
  bool value,
  void Function(Store, bool) set,
) =>
    SwitchListTile(
      title: Text(title),
      subtitle: Text(detail),
      value: value,
      onChanged: (v) {
        Haptics.select();
        context.read<Store>().update((s) => set(s, v));
      },
    );

ListTile _choice<T>(
  BuildContext context, {
  required IconData icon,
  required String title,
  required Map<T, String> options,
  required T value,
  required void Function(Store, T) set,
}) =>
    ListTile(
      leading: Icon(icon),
      title: Text(title),
      subtitle: Text(options[value] ?? '$value'),
      onTap: () async {
        final picked = await _pick(context, title, options, value);
        if (picked != null && context.mounted) context.read<Store>().update((s) => set(s, picked));
      },
    );

// ---------------------------------------------------------------- Appearance

class _AppearancePage extends StatelessWidget {
  const _AppearancePage();

  @override
  Widget build(BuildContext context) {
    final store = context.watch<Store>();
    return _Page(
      title: 'Appearance',
      children: [
        const _Section('Theme'),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Row(
            children: [
              for (final (i, choice) in const [('system', 'System'), ('light', 'Light'), ('dark', 'Dark')].indexed) ...[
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
        const _Section('Accent colour'),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Wrap(
            spacing: 14,
            runSpacing: 14,
            children: [
              for (final accent in accents)
                _Swatch(
                  accent: accent,
                  selected: store.accent == accent.id,
                  onTap: () {
                    Haptics.select();
                    store.update((s) => s.accent = accent.id);
                  },
                ),
            ],
          ),
        ),
        const _Section('Player'),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Row(
            children: [
              Expanded(
                child: _StyleChoice(
                  label: 'Record',
                  record: true,
                  selected: store.playerStyle == 'record',
                  onTap: () => store.update((s) => s.playerStyle = 'record'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _StyleChoice(
                  label: 'Cover only',
                  record: false,
                  selected: store.playerStyle == 'cover',
                  onTap: () => store.update((s) => s.playerStyle = 'cover'),
                ),
              ),
            ],
          ),
        ),
        const _Section('Motion and feel'),
        _Card(
          children: [
            _toggle(context, 'Cover colours', 'Tint the screens with colours from the song',
                store.ambient, (s, v) => s.ambient = v),
            _toggle(context, 'Reduce motion', 'Calmer screens, no spinning or drifting',
                store.reduceMotion, (s, v) => s.reduceMotion = v),
            _toggle(context, 'Vibration', 'A light tap on buttons and gestures',
                store.haptics, (s, v) => s.haptics = v),
          ],
        ),
      ],
    );
  }
}

class _Swatch extends StatelessWidget {
  const _Swatch({required this.accent, required this.selected, required this.onTap});

  final Accent accent;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final color = c.isDark ? accent.dark : accent.light;
    final on = c.isDark ? accent.onDark : accent.onLight;
    return Pressable(
      onTap: onTap,
      child: Column(
        children: [
          AnimatedContainer(
            duration: Motion.medium,
            width: 54,
            height: 54,
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: selected ? color : Colors.transparent, width: 2.5),
            ),
            child: Container(
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
              child: AnimatedScale(
                scale: selected ? 1 : 0,
                duration: Motion.medium,
                curve: Motion.settle,
                child: Icon(Icons.check_rounded, color: on, size: 22),
              ),
            ),
          ),
          const SizedBox(height: 4),
          Text(accent.label, style: TextStyle(fontSize: 12, color: selected ? c.text : c.muted)),
        ],
      ),
    );
  }
}

class _StyleChoice extends StatelessWidget {
  const _StyleChoice({required this.label, required this.record, required this.selected, required this.onTap});

  final String label;
  final bool record;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Pressable(
      onTap: onTap,
      child: Column(
        children: [
          AnimatedContainer(
            duration: Motion.medium,
            height: 104,
            decoration: BoxDecoration(
              color: c.surface,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: selected ? c.accent : c.line, width: selected ? 2.5 : 1),
            ),
            alignment: Alignment.center,
            child: SizedBox(
              width: 90,
              height: 64,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  if (record) const Positioned(right: 4, child: RecordDisc(size: 58)),
                  Positioned(
                    left: record ? 6 : 13,
                    child: Container(
                      width: 64,
                      height: 64,
                      decoration: BoxDecoration(color: c.covers[1], borderRadius: BorderRadius.circular(8)),
                      child: Icon(Icons.music_note_rounded, color: c.text.withValues(alpha: 0.5)),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(label, style: TextStyle(fontSize: 13, color: selected ? c.text : c.muted, fontWeight: selected ? FontWeight.w700 : FontWeight.w500)),
        ],
      ),
    );
  }
}

/// A tiny phone drawn in the colours of each choice, so the options show what they do.
class _ThemeChoice extends StatelessWidget {
  const _ThemeChoice({required this.value, required this.label, required this.selected, required this.onTap});

  final String value;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final accent = accentFor(context.watch<Store>().accent);
    final light = Palette.light.withAccent(accent);
    final dark = Palette.dark.withAccent(accent);
    final preview = switch (value) {
      'light' => _MiniPhone(light),
      'dark' => _MiniPhone(dark),
      _ => Stack(
          fit: StackFit.expand,
          children: [_MiniPhone(light), ClipPath(clipper: const _Diagonal(), child: _MiniPhone(dark))],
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
          Text(
            label,
            style: TextStyle(
              fontSize: 13,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              color: selected ? c.text : c.muted,
            ),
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

// ---------------------------------------------------------------- Playback

class _PlaybackPage extends StatelessWidget {
  const _PlaybackPage();

  @override
  Widget build(BuildContext context) {
    final store = context.watch<Store>();
    return _Page(
      title: 'Playback',
      children: [
        const _Section('Sound'),
        _Card(
          children: [
            _toggle(context, 'Skip silence', 'Jumps over quiet gaps, good for talks and podcasts',
                store.skipSilence, (s, v) => s.skipSilence = v),
            _toggle(context, 'Make quiet songs louder', 'Lifts the volume, with a limiter so loud songs do not crackle',
                store.boost, (s, v) => s.boost = v),
          ],
        ),
        const _Section('When the queue ends'),
        _Card(
          children: [
            _toggle(context, 'Keep playing similar songs', 'After a YouTube song, Seitify finds more like it',
                store.autoplay, (s, v) => s.autoplay = v),
          ],
        ),
        const _Section('Videos'),
        _Card(
          children: [
            _choice(
              context,
              icon: Icons.smart_display_rounded,
              title: 'Videos on this phone open in',
              options: const {'player': 'The video player', 'audio': 'The music player, as audio'},
              value: store.videosOpenIn,
              set: (s, v) => s.videosOpenIn = v,
            ),
            _choice(
              context,
              icon: Icons.high_quality_rounded,
              title: 'Online video quality',
              options: const {360: '360p · least data', 480: '480p', 720: '720p', 1080: '1080p · most data'},
              value: store.videoHeight,
              set: (s, v) => s.videoHeight = v,
            ),
          ],
        ),
        const _Note('Online videos use far more data than music. On mobile data, keep this low.'),
      ],
    );
  }
}

// ---------------------------------------------------------------- Streaming

class _StreamingPage extends StatelessWidget {
  const _StreamingPage();

  @override
  Widget build(BuildContext context) {
    final store = context.watch<Store>();
    return _Page(
      title: 'Streaming and data',
      children: [
        const _Section('Music quality'),
        _Card(
          children: [
            _choice(
              context,
              icon: Icons.wifi_rounded,
              title: 'Quality on Wi-Fi',
              options: _qualities,
              value: store.qualityWifi,
              set: (s, v) => s.qualityWifi = v,
            ),
            _choice(
              context,
              icon: Icons.signal_cellular_alt_rounded,
              title: 'Quality on mobile data',
              options: _qualities,
              value: store.qualityMobile,
              set: (s, v) => s.qualityMobile = v,
            ),
          ],
        ),
        const _Note('Streaming only ever fetches the sound, never the video. Songs you save use no data.'),
      ],
    );
  }
}

// ---------------------------------------------------------------- Downloads

class _DownloadsPage extends StatefulWidget {
  const _DownloadsPage();

  @override
  State<_DownloadsPage> createState() => _DownloadsPageState();
}

class _DownloadsPageState extends State<_DownloadsPage> {
  late Future<String> _version = Native.engineVersion();
  bool _updating = false;

  Future<void> _update() async {
    setState(() => _updating = true);
    try {
      final result = await Native.updateEngine();
      if (mounted) showMessage(context, result == 'DONE' ? 'Updated' : 'Already up to date');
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

  @override
  Widget build(BuildContext context) {
    final store = context.watch<Store>();
    return _Page(
      title: 'Downloads',
      children: [
        const _Section('Defaults'),
        _Card(
          children: [
            _choice(
              context,
              icon: Icons.audio_file_rounded,
              title: 'Format to start on',
              options: _saveFormats,
              value: store.saveFormat,
              set: (s, v) => s.saveFormat = v,
            ),
            _choice(
              context,
              icon: Icons.graphic_eq_rounded,
              title: 'MP3 quality',
              options: const {128: '128 kbps', 192: '192 kbps', 320: '320 kbps'},
              value: store.mp3Bitrate,
              set: (s, v) => s.mp3Bitrate = v,
            ),
            _choice(
              context,
              icon: Icons.video_file_rounded,
              title: 'MP4 quality',
              options: const {360: '360p', 480: '480p', 720: '720p', 1080: '1080p'},
              value: store.mp4Height,
              set: (s, v) => s.mp4Height = v,
            ),
          ],
        ),
        const _Section('yt-dlp'),
        _Card(
          children: [
            FutureBuilder(
              future: _version,
              builder: (context, snap) => ListTile(
                leading: const Icon(Icons.memory_rounded),
                title: const Text('Version'),
                subtitle: Text(snap.data ?? 'Starting'),
                trailing: _updating
                    ? const SizedBox.square(dimension: 22, child: CircularProgressIndicator(strokeWidth: 2.5))
                    : TextButton(onPressed: _update, child: const Text('Update')),
              ),
            ),
            _choice(
              context,
              icon: Icons.science_rounded,
              title: 'Updates',
              options: const {
                'stable': 'Stable · tested releases',
                'nightly': 'Nightly · site fixes days sooner',
              },
              value: store.engineChannel,
              set: (s, v) {
                s.engineChannel = v;
                Native.setUpdateChannel(v);
              },
            ),
          ],
        ),
        const _Note('yt-dlp reads over a thousand sites and updates itself once a day. If a site '
            'stops working, try Nightly, or open the page in the browser on the Downloads tab.'),
      ],
    );
  }
}

// ---------------------------------------------------------------- Library

class _LibraryPage extends StatelessWidget {
  const _LibraryPage();

  @override
  Widget build(BuildContext context) {
    final store = context.watch<Store>();
    final library = context.read<Library>();
    return _Page(
      title: 'Library and search',
      children: [
        const _Section('Library'),
        _Card(
          children: [
            ListTile(
              leading: const Icon(Icons.timer_rounded),
              title: const Text('Hide files shorter than'),
              subtitle: Text(store.minSeconds == 0 ? 'Show everything' : '${store.minSeconds} seconds'),
              onTap: () async {
                final v = await _pick(
                  context,
                  'Hide files shorter than',
                  const {0: 'Show everything', 15: '15 seconds', 30: '30 seconds', 60: '1 minute'},
                  store.minSeconds,
                );
                if (v == null) return;
                store.update((s) => s.minSeconds = v);
                if (library.permission) await library.refresh();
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
        const _Section('Search'),
        _Card(
          children: [
            _toggle(context, 'Remember searches', 'Shows your recent searches on the Search tab',
                store.keepSearches, (s, v) => s.keepSearches = v),
            ListTile(
              leading: const Icon(Icons.manage_search_rounded),
              title: const Text('Clear search history'),
              subtitle: Text('${store.searches.length} saved'),
              onTap: () {
                store.clearSearches();
                showMessage(context, 'Search history cleared');
              },
            ),
          ],
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------- Widgets

class _WidgetsPage extends StatelessWidget {
  const _WidgetsPage();

  @override
  Widget build(BuildContext context) => const _Page(
        title: 'Home screen widgets',
        children: [
          _Note('These are drawn with the real widget layout, so they look just as they will on your '
              'home screen.'),
          _WidgetPreview(kind: 'now', title: 'Now playing', detail: 'Cover, play, pause and skip. The record '
              'slides out while music plays.'),
          _WidgetPreview(
            kind: 'cover',
            title: 'Now playing, 2 × 2',
            detail: 'The cover fills the whole square, with the controls over it.',
            width: 170,
            height: 170,
          ),
          _WidgetPreview(kind: 'shortcuts', title: 'Shortcuts', detail: 'Search, save a copied link, or '
              'shuffle your liked songs.'),
        ],
      );
}

class _WidgetPreview extends StatefulWidget {
  const _WidgetPreview({
    required this.kind,
    required this.title,
    required this.detail,
    this.width = 340,
    this.height = 76,
  });

  final int width;
  final int height;

  final String kind;
  final String title;
  final String detail;

  @override
  State<_WidgetPreview> createState() => _WidgetPreviewState();
}

class _WidgetPreviewState extends State<_WidgetPreview> {
  late final Future<String?> _picture = Native.renderWidget(
    widget.kind,
    width: widget.width,
    height: widget.height,
  );

  Future<void> _add() async {
    final asked = await Native.pinWidget(widget.kind);
    if (!mounted) return;
    showMessage(
      context,
      asked
          ? 'Confirm on the next screen to place it'
          : 'Long-press your home screen, tap Widgets, then find Seitify',
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 18, 16, 0),
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(color: c.surface, borderRadius: BorderRadius.circular(20)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(widget.title, style: context.styles.section.copyWith(fontSize: 16)),
            const SizedBox(height: 2),
            Text(widget.detail, style: context.styles.rowDetail),
            const SizedBox(height: 14),
            // The launcher's own wallpaper sits behind a widget, so the preview gets one too.
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(16),
                gradient: LinearGradient(colors: [c.covers[0], c.covers[4]]),
              ),
              child: AspectRatio(
                aspectRatio: widget.width / widget.height,
                child: FutureBuilder(
                  future: _picture,
                  builder: (context, snap) {
                    final path = snap.data;
                    if (snap.hasError) return const Center(child: Icon(Icons.broken_image_rounded));
                    if (path == null) return const Center(child: CircularProgressIndicator(strokeWidth: 2.5));
                    return Image.file(File(path), fit: BoxFit.contain);
                  },
                ),
              ),
            ),
            const SizedBox(height: 14),
            FilledButton.icon(
              onPressed: _add,
              icon: const Icon(Icons.add_to_home_screen_rounded),
              label: const Text('Add to home screen'),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------- Backup

class _BackupPage extends StatefulWidget {
  const _BackupPage();

  @override
  State<_BackupPage> createState() => _BackupPageState();
}

class _BackupPageState extends State<_BackupPage> {
  bool _busy = false;

  Future<void> _run(Future<String> Function() job) async {
    setState(() => _busy = true);
    try {
      final message = await job();
      if (mounted && message.isNotEmpty) showMessage(context, message);
    } on Object catch (e) {
      if (mounted) showMessage(context, e is FormatException ? e.message : errorText(e));
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<String> _save() async {
    final store = context.read<Store>();
    final now = DateTime.now();
    String two(int n) => n.toString().padLeft(2, '0');
    final name = 'seitify-backup-${now.year}-${two(now.month)}-${two(now.day)}-${two(now.hour)}${two(now.minute)}.json';
    final where = await Native.saveBackup(name, store.exportBackup(now));
    return 'Saved to $where';
  }

  Future<String> _restore() async {
    final store = context.read<Store>();
    final text = await Native.pickBackup();
    if (text == null) return '';
    final result = store.restoreBackup(text);
    return 'Restored ${result.liked} liked songs and ${result.playlists} playlists';
  }

  @override
  Widget build(BuildContext context) {
    final store = context.watch<Store>();
    return _Page(
      title: 'Backup',
      children: [
        const _Note('A backup holds your liked songs, playlists, history and settings. It is saved in '
            'Downloads/Seitify, which stays when the app is uninstalled, so you can bring it all back '
            'on a new install or a new phone.'),
        const SizedBox(height: 8),
        _Card(
          children: [
            ListTile(
              leading: const Icon(Icons.save_alt_rounded),
              title: const Text('Save a backup now'),
              subtitle: Text('${store.liked.length} liked songs, ${store.playlists.length} playlists'),
              enabled: !_busy,
              onTap: () => _run(_save),
            ),
            ListTile(
              leading: const Icon(Icons.restore_rounded),
              title: const Text('Restore from a backup'),
              subtitle: const Text('Adds to what is here. Nothing is deleted.'),
              enabled: !_busy,
              onTap: () => _run(_restore),
            ),
          ],
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------- About

class _AboutPage extends StatelessWidget {
  const _AboutPage();

  @override
  Widget build(BuildContext context) => _Page(
        title: 'About',
        children: [
          const SizedBox(height: 16),
          const Center(child: RecordDisc(size: 96)),
          const SizedBox(height: 14),
          Center(child: Text('Seitify', style: context.styles.screenTitle)),
          Center(child: Text('Version $appVersion · made for Seita', style: context.styles.rowDetail)),
          const SizedBox(height: 20),
          _Card(
            children: [
              FutureBuilder(
                future: Native.engineVersion(),
                builder: (context, snap) => ListTile(
                  leading: const Icon(Icons.memory_rounded),
                  title: const Text('yt-dlp'),
                  subtitle: Text(snap.data ?? 'Starting'),
                ),
              ),
              ListTile(
                leading: const Icon(Icons.description_rounded),
                title: const Text('Licences'),
                subtitle: const Text('Fonts, yt-dlp, FFmpeg and Flutter packages'),
                onTap: () => showLicensePage(
                  context: context,
                  applicationName: 'Seitify',
                  applicationVersion: appVersion,
                ),
              ),
            ],
          ),
        ],
      );
}
