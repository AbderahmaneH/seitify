import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../audio/handler.dart';
import '../model/library.dart';
import '../model/store.dart';
import '../model/track.dart';
import '../native.dart';
import '../net/online.dart';
import 'link_sheet.dart';
import 'motion.dart';
import 'record.dart';
import 'theme.dart';
import 'widgets.dart';

class _Mood {
  const _Mood(this.label, this.query);

  final String label;
  final String query;
}

/// Starting points for when you do not know what you want to hear.
const _moods = [
  _Mood('Lo-fi', 'lofi hip hop beats'),
  _Mood('Workout', 'workout music mix'),
  _Mood('Late night', 'late night drive music'),
  _Mood('Focus', 'deep focus music'),
  _Mood('Chill', 'chill vibes songs'),
  _Mood('Throwback', '2000s throwback hits'),
];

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
  DateTime _shown = DateTime.now();

  @override
  void dispose() {
    _field.dispose();
    super.dispose();
  }

  void _useMood(_Mood mood) {
    _field.text = mood.label;
    FocusScope.of(context).unfocus();
    _run(mood.query);
  }

  void _search(String query) {
    final text = query.trim();
    if (text.isEmpty) return;
    if (text.startsWith('http')) {
      showLinkSheet(context, text);
      return;
    }
    context.read<Store>().addSearch(text);
    _run(text);
  }

  void _useRecent(String query) {
    _field.text = query;
    FocusScope.of(context).unfocus();
    _search(query);
  }

  Future<void> _run(String text) async {
    final token = ++_token;
    setState(() {
      _searching = true;
      _error = null;
      _results = [];
    });
    try {
      final results = await context.read<Online>().search(text);
      if (token == _token) {
        setState(() {
          _results = results;
          _shown = DateTime.now();
        });
      }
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
      backgroundColor: Colors.transparent,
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
                            _token++;
                            _field.clear();
                            _results = [];
                            _error = null;
                            _searching = false;
                          }),
                        ),
                ),
              ),
            ),
            Expanded(
              child: AnimatedSwitcher(
                duration: Motion.medium,
                child: KeyedSubtree(
                  key: ValueKey(_searching ? 'searching' : (_field.text.isEmpty ? 'idle' : 'results')),
                  child: _body(handler, local),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _body(SeitifyHandler handler, List<Track> local) {
    if (_searching && local.isEmpty) return const _Skeleton();
    if (local.isEmpty && _results.isEmpty) return _idle();
    return ListView(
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
            Reveal(
              index: i,
              since: _shown,
              child: TrackTile(track: t, onTap: () => handler.playTracks(_results, index: i)),
            ),
        ],
      ],
    );
  }

  Widget _idle() {
    final error = _error;
    if (error != null) return EmptyState(icon: Icons.wifi_off_rounded, text: error);
    if (_field.text.isNotEmpty) {
      return Align(
        alignment: Alignment.topLeft,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
          child: Text(
            'Press search on the keyboard to look on YouTube.',
            style: TextStyle(color: context.colors.muted, fontSize: 14),
          ),
        ),
      );
    }
    final store = context.watch<Store>();
    final recent = store.keepSearches ? store.searches : const <String>[];
    return CustomScrollView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      slivers: [
        if (recent.isNotEmpty) ...[
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 6, 8, 8),
              child: Row(
                children: [
                  Expanded(child: Text('Recent', style: context.styles.section.copyWith(fontSize: 16))),
                  TextButton(
                    onPressed: store.clearSearches,
                    style: TextButton.styleFrom(foregroundColor: context.colors.muted),
                    child: const Text('Clear'),
                  ),
                ],
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 14),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final query in recent)
                    InputChip(
                      label: Text(query),
                      avatar: Icon(Icons.history_rounded, size: 18, color: context.colors.muted),
                      onPressed: () => _useRecent(query),
                      onDeleted: () => store.removeSearch(query),
                      deleteIconColor: context.colors.faint,
                    ),
                ],
              ),
            ),
          ),
        ],
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(20, 10, 20, 16),
          sliver: SliverGrid.builder(
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2,
              crossAxisSpacing: 12,
              mainAxisSpacing: 12,
              childAspectRatio: 1.75,
            ),
            itemCount: _moods.length,
            itemBuilder: (context, i) => Reveal(
              index: i,
              since: _shown,
              child: _MoodTile(mood: _moods[i], index: i, onTap: () => _useMood(_moods[i])),
            ),
          ),
        ),
      ],
    );
  }
}

/// A coloured card with a record slipping out of its corner.
class _MoodTile extends StatelessWidget {
  const _MoodTile({required this.mood, required this.index, required this.onTap});

  static const _disc = 104.0;

  final _Mood mood;
  final int index;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Pressable(
      onTap: onTap,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: ColoredBox(
          color: c.covers[index % c.covers.length],
          child: Stack(
            children: [
              const Positioned(right: -30, bottom: -30, child: RecordDisc(size: _disc)),
              Padding(
                padding: const EdgeInsets.all(14),
                child: Text(
                  mood.label,
                  style: TextStyle(
                    fontFamily: Fonts.display,
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    color: c.text,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Grey rows that breathe while results are on their way.
class _Skeleton extends StatefulWidget {
  const _Skeleton();

  @override
  State<_Skeleton> createState() => _SkeletonState();
}

class _SkeletonState extends State<_Skeleton> with SingleTickerProviderStateMixin {
  static const _rows = 6;

  late final _breath = AnimationController(vsync: this, duration: const Duration(milliseconds: 900))
    ..repeat(reverse: true);

  @override
  void dispose() {
    _breath.dispose();
    super.dispose();
  }

  Widget _bar(double width, double height, Color color) => Container(
        width: width,
        height: height,
        decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(5)),
      );

  @override
  Widget build(BuildContext context) {
    final color = context.colors.raised;
    return ListView.builder(
      physics: const NeverScrollableScrollPhysics(),
      padding: const EdgeInsets.only(top: 30),
      itemCount: _rows,
      itemBuilder: (context, i) => FadeTransition(
        opacity: Tween(begin: 0.45, end: 1.0)
            .animate(CurvedAnimation(parent: _breath, curve: Curves.easeInOut)),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 7),
          child: Row(
            children: [
              _bar(52, 52, color),
              const SizedBox(width: 14),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _bar(170.0 - i * 14, 13, color),
                  const SizedBox(height: 8),
                  _bar(100.0 - i * 6, 11, color),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
