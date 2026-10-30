import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../native.dart';
import '../net/downloads.dart';
import 'link_sheet.dart';
import 'theme.dart';
import 'widgets.dart';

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
    final active = items.where((i) => i.isActive).toList();
    final finished = items.where((i) => !i.isActive).toList();
    return Scaffold(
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
            const Padding(
              padding: EdgeInsets.fromLTRB(20, 10, 20, 0),
              child: Text(
                'Seitify checks the link and shows every format it can be saved in. '
                'You can also share a link here from YouTube or your browser.',
                style: TextStyle(color: Palette.muted, fontSize: 13, height: 1.4),
              ),
            ),
            if (active.isNotEmpty) ...[
              const SectionTitle('In progress'),
              for (final item in active) _DownloadTile(item: item),
            ],
            if (finished.isNotEmpty) ...[
              const SectionTitle('Finished'),
              for (final item in finished) _DownloadTile(item: item),
              const Padding(
                padding: EdgeInsets.fromLTRB(20, 12, 20, 0),
                child: Text('Saved in Music/Seitify and Movies/Seitify',
                    style: TextStyle(color: Palette.faint, fontSize: 12)),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _DownloadTile extends StatelessWidget {
  const _DownloadTile({required this.item});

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

  Color get _statusColor => switch (item.status) {
        'done' => Palette.success,
        'failed' => Palette.danger,
        _ => Palette.muted,
      };

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 7, 6, 7),
      child: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: SizedBox.square(
              dimension: 52,
              child: item.thumbnail.isEmpty
                  ? const ColoredBox(
                      color: Palette.raised,
                      child: Icon(Icons.download_rounded, color: Palette.faint),
                    )
                  : Transform.scale(
                      scale: item.thumbnail.contains('hqdefault') ? 4 / 3 : 1,
                      child: CachedNetworkImage(
                        imageUrl: item.thumbnail,
                        fit: BoxFit.cover,
                        errorWidget: (_, _, _) => const ColoredBox(color: Palette.raised),
                      ),
                    ),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(item.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: Styles.rowTitle),
                const SizedBox(height: 2),
                Text('${item.label} · $_status',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: Styles.rowDetail.copyWith(color: _statusColor)),
                if (item.status == 'running')
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: LinearProgressIndicator(
                      value: item.stage == 'Downloading' ? item.progress : null,
                      minHeight: 3,
                      borderRadius: const BorderRadius.all(Radius.circular(2)),
                    ),
                  ),
              ],
            ),
          ),
          IconButton(
            tooltip: item.isActive ? 'Cancel' : 'Remove from list',
            icon: const Icon(Icons.close_rounded, size: 20, color: Palette.faint),
            onPressed: () =>
                item.isActive ? Native.cancelDownload(item.id) : Native.clearDownload(item.id),
          ),
        ],
      ),
    );
  }
}
