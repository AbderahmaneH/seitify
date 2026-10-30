import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../audio/handler.dart';
import '../model/store.dart';
import '../model/track.dart';
import '../native.dart';
import '../net/formats.dart';
import '../net/online.dart';
import 'theme.dart';
import 'widgets.dart';

/// Reads a link, says what it can be saved as, and saves or plays it.
Future<void> showLinkSheet(BuildContext context, String url) => showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (_) => _LinkSheet(url: url),
    );

class _LinkSheet extends StatefulWidget {
  const _LinkSheet({required this.url});

  final String url;

  @override
  State<_LinkSheet> createState() => _LinkSheetState();
}

class _LinkSheetState extends State<_LinkSheet> {
  late Future<LinkInfo> _info = context.read<Online>().inspect(widget.url);
  int _format = 0;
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
    );
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final height = MediaQuery.sizeOf(context).height;
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: height * 0.82),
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
    );
  }

  Widget _failed(String reason) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('This link cannot be saved', style: Styles.section),
            const SizedBox(height: 6),
            Text(reason, style: Styles.rowDetail.copyWith(height: 1.4)),
            const SizedBox(height: 18),
            OutlinedButton(
              onPressed: () => setState(() => _info = context.read<Online>().inspect(widget.url)),
              child: const Text('Try again'),
            ),
          ],
        ),
      );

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
    final format = formats[_format];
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
                selected: i == _format,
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
            child: Text(format.note, style: Styles.rowDetail),
          ),
        const SizedBox(height: 12),
        for (final (i, o) in format.options.indexed)
          _QualityRow(
            option: o,
            selected: i == selected,
            onTap: () => setState(() => _option = i),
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
          child: Text(_saveLabel(format, option)),
        ),
        if (!info.isPlaylist) _playButton(info),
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
        style: TextButton.styleFrom(foregroundColor: Palette.muted),
        child: const Text('Just play it, audio only'),
      );
}

class _Checking extends StatelessWidget {
  const _Checking();

  @override
  Widget build(BuildContext context) => const Padding(
        padding: EdgeInsets.fromLTRB(20, 4, 20, 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Checking this link', style: Styles.section),
            SizedBox(height: 6),
            Text('Finding out what it can be saved as', style: Styles.rowDetail),
            SizedBox(height: 18),
            LinearProgressIndicator(minHeight: 3, borderRadius: BorderRadius.all(Radius.circular(2))),
          ],
        ),
      );
}

class _Result extends StatelessWidget {
  const _Result({required this.info, required this.body});

  final LinkInfo info;
  final Widget body;

  @override
  Widget build(BuildContext context) {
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
                        style: Styles.rowTitle.copyWith(fontSize: 16, height: 1.25)),
                    if (detail.isNotEmpty) ...[
                      const SizedBox(height: 3),
                      Text(detail, maxLines: 1, overflow: TextOverflow.ellipsis, style: Styles.rowDetail),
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
    final color = good ? Palette.success : Palette.danger;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(good ? Icons.check_circle_rounded : Icons.block_rounded, size: 18, color: color),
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
  Widget build(BuildContext context) => Material(
        color: selected ? Palette.accent : Palette.raised,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: selected ? Palette.onAccent : Palette.text,
                    )),
                Text(detail,
                    style: TextStyle(
                      fontSize: 11,
                      color: selected ? Palette.onAccent.withValues(alpha: 0.7) : Palette.muted,
                    )),
              ],
            ),
          ),
        ),
      );
}

class _QualityRow extends StatelessWidget {
  const _QualityRow({required this.option, required this.selected, required this.onTap});

  final SaveOption option;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 10),
          child: Row(
            children: [
              Icon(
                selected ? Icons.radio_button_checked_rounded : Icons.radio_button_off_rounded,
                size: 20,
                color: selected ? Palette.accent : Palette.faint,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  option.label,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                    color: selected ? Palette.text : Palette.muted,
                  ),
                ),
              ),
              if (option.size > 0) Text(formatSize(option.size), style: Styles.time),
            ],
          ),
        ),
      );
}
