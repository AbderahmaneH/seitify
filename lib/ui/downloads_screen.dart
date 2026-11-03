import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../native.dart';
import '../net/downloads.dart';
import 'link_sheet.dart';
import 'motion.dart';
import 'theme.dart';
import 'widgets.dart';

/// Opens Seitify's browser, and the link sheet for whatever video was picked there.
Future<void> browseSites(BuildContext context, {String? url}) async {
  final c = context.colors;
  final picked = await Native.openBrowser(url: url, colors: {
    'background': c.background.toARGB32(),
    'surface': c.surface.toARGB32(),
    'text': c.text.toARGB32(),
    'muted': c.muted.toARGB32(),
    'accent': c.accent.toARGB32(),
    'onAccent': c.onAccent.toARGB32(),
  });
  if (picked == null || !context.mounted) return;
  showLinkSheet(context, picked['url'] as String, access: (picked['access'] as Map).cast<String, String>());
}

/// Reads the clipboard and opens the link sheet, or says why it cannot.
Future<void> pasteLink(BuildContext context) async {
  final text = (await Clipboard.getData('text/plain'))?.text?.trim() ?? '';
  if (!context.mounted) return;
  if (!text.startsWith('http')) {
    showMessage(context, text.isEmpty ? 'Nothing copied yet' : 'That does not look like a link');
    return;
  }
  showLinkSheet(context, text);
}

class DownloadsScreen extends StatefulWidget {
  const DownloadsScreen({super.key});

  @override
  State<DownloadsScreen> createState() => _DownloadsScreenState();
}

class _DownloadsScreenState extends State<DownloadsScreen> {
  final _field = TextEditingController();

  @override
  void dispose() {
    _field.dispose();
    super.dispose();
  }

  void _open() {
    final url = _field.text.trim();
    if (!url.startsWith('http')) {
      showMessage(context, 'That does not look like a link');
      return;
    }
    showLinkSheet(context, url);
    _field.clear();
  }

  @override
  Widget build(BuildContext context) {
    final items = context.watch<Downloads>().items;
    final c = context.colors;
    final active = items.where((i) => i.isActive).toList();
    final finished = items.where((i) => !i.isActive).toList();
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: SafeArea(
        bottom: false,
        child: ListView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: const EdgeInsets.only(bottom: 16),
          children: [
            const ScreenTitle('Downloads'),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: TextField(
                controller: _field,
                keyboardType: TextInputType.url,
                textInputAction: TextInputAction.go,
                onSubmitted: (_) => _open(),
                decoration: InputDecoration(
                  hintText: 'Paste a video link',
                  prefixIcon: const Icon(Icons.link_rounded),
                  suffixIcon: TextButton(
                    onPressed: () => pasteLink(context),
                    child: const Text('Paste'),
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 10, 20, 0),
              child: Text(
                'Seitify checks the link and shows every format it can be saved in. '
                'You can also share a link here from YouTube or your browser.',
                style: context.styles.note,
              ),
            ),
            const _BrowseCard(),
            if (active.isNotEmpty) ...[
              const SectionTitle('In progress'),
              for (final item in active) _DownloadTile(key: ValueKey(item.id), item: item),
            ],
            if (finished.isNotEmpty) ...[
              const SectionTitle('Finished'),
              for (final item in finished) _DownloadTile(key: ValueKey(item.id), item: item),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
                child: Text('Saved in Music/Seitify and Movies/Seitify',
                    style: TextStyle(color: c.faint, fontSize: 12)),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// The way in for sites yt-dlp cannot read, or that need a login.
class _BrowseCard extends StatelessWidget {
  const _BrowseCard();

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final styles = context.styles;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
      child: Pressable(
        scale: 0.98,
        onTap: () => browseSites(context),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: c.surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: c.line),
          ),
          child: Row(
            children: [
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(color: c.accent, borderRadius: BorderRadius.circular(12)),
                child: Icon(Icons.travel_explore_rounded, color: c.onAccent),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Find videos on any site', style: styles.rowTitle),
                    const SizedBox(height: 2),
                    Text(
                      'Open the page and play the video, and Seitify catches it. Log in there for '
                      'sites that need an account.',
                      style: styles.rowDetail.copyWith(height: 1.35),
                    ),
                  ],
                ),
              ),
              Icon(Icons.chevron_right_rounded, color: c.faint),
            ],
          ),
        ),
      ),
    );
  }
}

class _DownloadTile extends StatelessWidget {
  const _DownloadTile({super.key, required this.item});

  final DownloadItem item;

  String get _status => switch (item.status) {
        'queued' => 'Waiting',
        'running' => item.stage.isEmpty
            ? 'Starting'
            : item.stage == 'Downloading'
                ? 'Downloading ${(item.progress * 100).round()}%'
                : item.stage,
        'done' => item.saved > 1 ? '${item.saved} files saved' : 'Saved',
        'canceled' => 'Canceled',
        _ => item.error ?? 'Failed',
      };

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final styles = context.styles;
    final statusColor = switch (item.status) {
      'done' => c.success,
      'failed' => c.danger,
      _ => c.muted,
    };
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 7, 6, 7),
      child: Row(
        children: [
          _Thumb(item: item),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(item.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: styles.rowTitle),
                const SizedBox(height: 2),
                AnimatedDefaultTextStyle(
                  duration: Motion.medium,
                  style: styles.rowDetail.copyWith(color: statusColor),
                  child: Text('${item.label} · $_status', maxLines: 2, overflow: TextOverflow.ellipsis),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: item.isActive ? 'Cancel' : 'Remove from list',
            icon: Icon(Icons.close_rounded, size: 20, color: c.faint),
            onPressed: () =>
                item.isActive ? Native.cancelDownload(item.id) : Native.clearDownload(item.id),
          ),
        ],
      ),
    );
  }
}

/// The picture doubles as the progress meter: a ring fills around it, then a tick draws itself.
class _Thumb extends StatelessWidget {
  const _Thumb({required this.item});

  static const _size = 54.0;

  final DownloadItem item;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final running = item.status == 'running' || item.status == 'queued';
    final measured = item.status == 'running' && item.stage == 'Downloading';
    return ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: SizedBox.square(
        dimension: _size,
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (item.thumbnail.isEmpty)
              ColoredBox(color: c.raised, child: Icon(Icons.music_note_rounded, color: c.faint))
            else
              Transform.scale(
                scale: item.thumbnail.contains('hqdefault') ? 4 / 3 : 1,
                child: CachedNetworkImage(
                  imageUrl: item.thumbnail,
                  fit: BoxFit.cover,
                  errorWidget: (context, _, _) => ColoredBox(color: c.raised),
                ),
              ),
            AnimatedContainer(
              duration: Motion.medium,
              color: Colors.black.withValues(alpha: item.status == 'done' ? 0.28 : (running ? 0.52 : 0)),
            ),
            if (running)
              Center(
                child: SizedBox.square(
                  dimension: 30,
                  child: TweenAnimationBuilder<double>(
                    tween: Tween(end: item.progress),
                    duration: Motion.medium,
                    builder: (context, value, _) => CircularProgressIndicator(
                      value: measured ? value : null,
                      strokeWidth: 3,
                      color: Colors.white,
                      backgroundColor: Colors.white24,
                    ),
                  ),
                ),
              ),
            if (item.status == 'done') const Center(child: _DrawnTick()),
          ],
        ),
      ),
    );
  }
}

class _DrawnTick extends StatelessWidget {
  const _DrawnTick();

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 1),
        duration: const Duration(milliseconds: 420),
        curve: Curves.easeOutCubic,
        builder: (context, t, _) => CustomPaint(size: const Size.square(26), painter: _TickPainter(t)),
      );
}

class _TickPainter extends CustomPainter {
  const _TickPainter(this.t);

  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final path = Path()
      ..moveTo(w * 0.16, w * 0.54)
      ..lineTo(w * 0.42, w * 0.78)
      ..lineTo(w * 0.86, w * 0.26);
    final paint = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.4
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    for (final metric in path.computeMetrics()) {
      canvas.drawPath(metric.extractPath(0, metric.length * t), paint);
    }
  }

  @override
  bool shouldRepaint(_TickPainter old) => old.t != t;
}
