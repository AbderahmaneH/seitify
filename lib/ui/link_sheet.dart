import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../audio/handler.dart';
import '../model/store.dart';
import '../model/track.dart';
import '../native.dart';
import '../net/formats.dart';
import '../net/online.dart';
import 'motion.dart';
import 'theme.dart';
import 'video_screen.dart';
import 'widgets.dart';

/// Reads a link, says what it can be saved as, and saves, plays or shows it. [access] carries
/// the login and browser of links found in Seitify's browser.
Future<void> showLinkSheet(BuildContext context, String url, {Map<String, String> access = const {}}) =>
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (_) => _LinkSheet(url: url, access: access),
    );

class _LinkSheet extends StatefulWidget {
  const _LinkSheet({required this.url, required this.access});

  final String url;
  final Map<String, String> access;

  @override
  State<_LinkSheet> createState() => _LinkSheetState();
}

class _LinkSheetState extends State<_LinkSheet> {
  late Future<LinkInfo> _info = context.read<Online>().inspect(widget.url, access: widget.access);
  int? _format;
  int? _option;
  bool _playlist = false;

  /// Starts on the qualities chosen in Settings, or the closest this link has.
  int _defaultOption(SaveFormat format) {
    final store = context.read<Store>();
    final wanted = format.isVideo ? '${store.mp4Height}p' : '${store.mp3Bitrate} kbps';
    final exact = format.options.indexWhere((o) => o.label == wanted);
    if (exact >= 0) return exact;
    if (!format.isVideo) return 0;
    final below = format.options.indexWhere((o) => (int.tryParse(o.label.replaceAll('p', '')) ?? 0) < store.mp4Height);
    return below >= 0 ? below : 0;
  }

  Future<void> _save(LinkInfo info, SaveOption option) async {
    await Native.download(
      url: widget.url,
      spec: option.spec,
      title: info.track.title,
      thumbnail: info.thumbnail,
      infoFile: _playlist ? '' : info.infoFile,
      playlist: _playlist || info.isPlaylist,
      access: info.access,
    );
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final height = MediaQuery.sizeOf(context).height;
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: height * 0.82),
        child: AnimatedSize(
          duration: Motion.medium,
          curve: Curves.easeOutCubic,
          alignment: Alignment.bottomCenter,
          child: FutureBuilder(
            future: _info,
            builder: (context, snap) {
              if (snap.hasError) return _failed(errorText(snap.error!));
              final info = snap.data;
              if (info == null) return const _Checking();
              return _Result(
                info: info,
                body: info.blocked == null ? _choices(info) : _blocked(info),
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _failed(String reason) {
    final styles = context.styles;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('This link cannot be saved', style: styles.section),
          const SizedBox(height: 6),
          Text(reason, style: styles.note),
          const SizedBox(height: 18),
          OutlinedButton(
            onPressed: () => setState(() => _info = context.read<Online>().inspect(widget.url, access: widget.access)),
            child: const Text('Try again'),
          ),
        ],
      ),
    );
  }

  Widget _blocked(LinkInfo info) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Verdict(text: info.blocked!, good: false),
          if (info.live && info.videoId.isNotEmpty) ...[
            const SizedBox(height: 12),
            _playButton(info),
          ],
        ],
      );

  Widget _choices(LinkInfo info) {
    final formats = info.saves;
    // Starts on the format chosen in Settings when this link has it.
    final wanted = context.read<Store>().saveFormat;
    final current = _format ?? formats.indexWhere((f) => f.name == wanted).clamp(0, formats.length - 1);
    final format = formats[current];
    final selected = _option ?? _defaultOption(format);
    final option = format.options[selected];
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Verdict(text: info.verdict, good: true),
        const SizedBox(height: 16),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final (i, f) in formats.indexed)
              _FormatChip(
                label: f.name,
                detail: f.isVideo ? 'Video' : 'Audio',
                selected: i == current,
                onTap: () => setState(() {
                  _format = i;
                  _option = null;
                }),
              ),
          ],
        ),
        if (format.note.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Text(format.note, style: context.styles.rowDetail),
          ),
        const SizedBox(height: 12),
        AnimatedSwitcher(
          duration: Motion.quick,
          child: Column(
            key: ValueKey(format.name),
            children: [
              for (final (i, o) in format.options.indexed)
                _QualityRow(
                  option: o,
                  selected: i == selected,
                  onTap: () => setState(() => _option = i),
                ),
            ],
          ),
        ),
        if (info.inPlaylist)
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(info.isPlaylist ? 'Save all ${info.count} items' : 'Save the whole playlist'),
            value: _playlist || info.isPlaylist,
            onChanged: info.isPlaylist ? null : (v) => setState(() => _playlist = v),
          ),
        const SizedBox(height: 14),
        FilledButton(
          onPressed: () => _save(info, option),
          child: SwapText(
            _saveLabel(format, option),
            alignment: Alignment.center,
            style: const TextStyle(fontFamily: Fonts.text, fontSize: 15, fontWeight: FontWeight.w700),
          ),
        ),
        if (!info.isPlaylist) _playButtons(info),
      ],
    );
  }

  String _saveLabel(SaveFormat format, SaveOption option) => [
        'Save ${format.name}',
        option.label,
        if (option.size > 0) formatSize(option.size),
      ].join(' · ');

  Widget _playButton(LinkInfo info) => TextButton(
        onPressed: () {
          context.read<SeitifyHandler>().playTracks([info.track]);
          Navigator.pop(context);
        },
        style: TextButton.styleFrom(foregroundColor: context.colors.muted),
        child: const Text('Just play it, audio only'),
      );

  Widget _playButtons(LinkInfo info) {
    if (!info.hasVideo) return _playButton(info);
    return Row(
      children: [
        Expanded(
          child: TextButton.icon(
            onPressed: () {
              final navigator = Navigator.of(context);
              navigator.pop();
              VideoScreen.open(navigator.context, info.track, access: info.access);
            },
            icon: const Icon(Icons.smart_display_rounded, size: 20),
            label: const Text('Watch'),
          ),
        ),
        Expanded(child: _playButton(info)),
      ],
    );
  }
}

class _Checking extends StatelessWidget {
  const _Checking();

  @override
  Widget build(BuildContext context) {
    final styles = context.styles;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 28),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Checking this link', style: styles.section),
          const SizedBox(height: 6),
          Text('Finding out what it can be saved as', style: styles.rowDetail),
          const SizedBox(height: 18),
          const LinearProgressIndicator(minHeight: 3, borderRadius: BorderRadius.all(Radius.circular(2))),
        ],
      ),
    );
  }
}

class _Result extends StatelessWidget {
  const _Result({required this.info, required this.body});

  final LinkInfo info;
  final Widget body;

  @override
  Widget build(BuildContext context) {
    final styles = context.styles;
    final track = info.track;
    final detail = [
      if (track.artist.isNotEmpty) track.artist,
      if (track.duration > Duration.zero) formatDuration(track.duration),
    ].join(' · ');
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              TrackArt(track, size: 68, radius: 10),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(track.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: styles.rowTitle.copyWith(fontSize: 16, height: 1.25)),
                    if (detail.isNotEmpty) ...[
                      const SizedBox(height: 3),
                      Text(detail, maxLines: 1, overflow: TextOverflow.ellipsis, style: styles.rowDetail),
                    ],
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          body,
        ],
      ),
    );
  }
}

/// The plain answer to whether this link can be saved at all.
class _Verdict extends StatelessWidget {
  const _Verdict({required this.text, required this.good});

  final String text;
  final bool good;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final color = good ? c.success : c.danger;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TweenAnimationBuilder<double>(
          tween: Tween(begin: 0.4, end: 1),
          duration: Motion.slow,
          curve: Curves.elasticOut,
          child: Icon(good ? Icons.check_circle_rounded : Icons.block_rounded, size: 18, color: color),
          builder: (context, scale, child) => Transform.scale(scale: scale, child: child),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(text, style: TextStyle(color: color, fontSize: 14, fontWeight: FontWeight.w600)),
        ),
      ],
    );
  }
}

class _FormatChip extends StatelessWidget {
  const _FormatChip({
    required this.label,
    required this.detail,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final String detail;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Pressable(
      onTap: onTap,
      child: AnimatedContainer(
        duration: Motion.quick,
        padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
        decoration: BoxDecoration(
          color: selected ? c.accent : c.raised,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: selected ? c.onAccent : c.text,
                )),
            Text(detail,
                style: TextStyle(
                  fontSize: 11,
                  color: selected ? c.onAccent.withValues(alpha: 0.75) : c.muted,
                )),
          ],
        ),
      ),
    );
  }
}

class _QualityRow extends StatelessWidget {
  const _QualityRow({required this.option, required this.selected, required this.onTap});

  final SaveOption option;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 10),
        child: Row(
          children: [
            AnimatedContainer(
              duration: Motion.quick,
              width: 20,
              height: 20,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: selected ? c.accent : c.faint,
                  width: selected ? 6 : 2,
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: AnimatedDefaultTextStyle(
                duration: Motion.quick,
                style: TextStyle(
                  fontFamily: Fonts.text,
                  fontSize: 15,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                  color: selected ? c.text : c.muted,
                ),
                child: Text(option.label),
              ),
            ),
            if (option.size > 0) Text(formatSize(option.size), style: context.styles.time),
          ],
        ),
      ),
    );
  }
}
