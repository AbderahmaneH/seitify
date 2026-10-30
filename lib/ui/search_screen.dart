import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../audio/handler.dart';
import '../model/library.dart';
import '../model/track.dart';
import '../native.dart';
import '../net/online.dart';
import 'link_sheet.dart';
import 'theme.dart';
import 'widgets.dart';

/// Phone matches appear while typing. YouTube is only asked on submit, which saves data.
class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key});

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  final _field = TextEditingController();
  List<Track> _results = [];
  bool _searching = false;
  String? _error;
  int _token = 0;

  @override
  void dispose() {
    _field.dispose();
    super.dispose();
  }

  Future<void> _search(String query) async {
    final text = query.trim();
    if (text.isEmpty) return;
    if (text.startsWith('http')) {
      showLinkSheet(context, text);
      return;
    }
    final token = ++_token;
    setState(() {
      _searching = true;
      _error = null;
    });
    try {
      final results = await context.read<Online>().search(text);
      if (token == _token) setState(() => _results = results);
    } on Object catch (e) {
      if (token == _token) setState(() => _error = 'Search failed. ${errorText(e)}');
    } finally {
      if (token == _token) setState(() => _searching = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final handler = context.read<SeitifyHandler>();
    final library = context.watch<Library>();
    final query = _field.text.trim().toLowerCase();
    final local = query.isEmpty
        ? const <Track>[]
        : [...library.songs, ...library.videos]
            .where((t) =>
                t.title.toLowerCase().contains(query) || t.artist.toLowerCase().contains(query))
            .take(6)
            .toList();
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            const ScreenTitle('Search'),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
              child: TextField(
                controller: _field,
                textInputAction: TextInputAction.search,
                onChanged: (_) => setState(() {}),
                onSubmitted: _search,
                decoration: InputDecoration(
                  hintText: 'Songs, artists or a link',
                  prefixIcon: const Icon(Icons.search_rounded),
                  suffixIcon: _field.text.isEmpty
                      ? null
                      : IconButton(
                          icon: const Icon(Icons.close_rounded, size: 20),
                          onPressed: () => setState(() {
                            _field.clear();
                            _results = [];
                            _error = null;
                          }),
                        ),
                ),
              ),
            ),
            SizedBox(
              height: 2,
              child: _searching ? const LinearProgressIndicator(minHeight: 2) : null,
            ),
            Expanded(
              child: local.isEmpty && _results.isEmpty
                  ? _hint()
                  : ListView(
                      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                      padding: const EdgeInsets.only(bottom: 16),
                      children: [
                        if (local.isNotEmpty) ...[
                          const SectionTitle('On your phone'),
                          for (final (i, t) in local.indexed)
                            TrackTile(track: t, onTap: () => handler.playTracks(local, index: i)),
                        ],
                        if (_results.isNotEmpty) ...[
                          const SectionTitle('YouTube'),
                          for (final (i, t) in _results.indexed)
                            TrackTile(track: t, onTap: () => handler.playTracks(_results, index: i)),
                        ],
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _hint() {
    if (_searching) return const SizedBox.shrink();
    final error = _error;
    if (error != null) return EmptyState(icon: Icons.wifi_off_rounded, text: error);
    return Align(
      alignment: Alignment.topLeft,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
        child: Text(
          _field.text.isEmpty
              ? 'Your own files show up as you type.'
              : 'Press search on the keyboard to look on YouTube.',
          style: const TextStyle(color: Palette.muted, fontSize: 14),
        ),
      ),
    );
  }
}
