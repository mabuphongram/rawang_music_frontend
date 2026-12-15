import 'package:animated_text_kit/animated_text_kit.dart';
import 'package:flutter/material.dart';
import 'package:rawang_melodies/data/local/entity/entities.dart';
import 'package:rawang_melodies/ui/components/compact_track_row.dart';
import 'package:rawang_melodies/ui/components/track_cover.dart';

class SongsSection extends StatefulWidget {
  final List<TrackEntity> tracks;
  final List<AlbumEntity> albums;
  final List<OwnerEntity> owners;
  final String? currentPlayingTrackId;
  final int onlineCount;
  final List<String> onlineNames;
  final void Function(TrackEntity, List<TrackEntity>) onPlayTrack;
  final void Function(TrackEntity) onToggleDownload;
  final void Function(TrackEntity) onToggleFavorite;
  final VoidCallback onBrowseAll;

  const SongsSection({
    super.key,
    required this.tracks,
    required this.albums,
    required this.owners,
    required this.currentPlayingTrackId,
    required this.onlineCount,
    required this.onlineNames,
    required this.onPlayTrack,
    required this.onToggleDownload,
    required this.onToggleFavorite,
    required this.onBrowseAll,
  });

  @override
  State<SongsSection> createState() => _SongsSectionState();
}

class _SongsSectionState extends State<SongsSection> {
  static const String _newTab = 'New';
  static const String _popularTab = 'Popular';
  String _selectedTab = _popularTab;

  List<TrackEntity> get _sourceTracks => widget.tracks;

  List<String> get _tabs {
    final genres = <String>{};
    for (final track in _sourceTracks) {
      final genre = track.genre.trim();
      if (genre.isNotEmpty) genres.add(genre);
    }
    return [
      _newTab,
      _popularTab,
      ...genres.where((g) => g != _newTab && g != _popularTab),
    ];
  }

  List<TrackEntity> get _visibleTracks {
    if (_selectedTab == _popularTab) {
      final list = List<TrackEntity>.from(_sourceTracks);
      list.sort((a, b) => b.playCount.compareTo(a.playCount));
      return list;
    }

    final source = _sourceTracks;
    List<TrackEntity> list;
    if (_selectedTab == _newTab) {
      list = List<TrackEntity>.from(source);
    } else {
      list = source.where((t) => t.genre == _selectedTab).toList();
    }

    if (_selectedTab == _newTab) {
      final hasDates = list.any((t) => t.createdAtMillis > 0);
      if (!hasDates) {
        return list.reversed.toList();
      }
      list.sort((a, b) => b.createdAtMillis.compareTo(a.createdAtMillis));
      return list;
    }

    list.sort((a, b) => b.playCount.compareTo(a.playCount));
    return list;
  }

  Widget _buildOnlineNames(ThemeData theme) {
    if (widget.onlineNames.isEmpty) return const SizedBox.shrink();
    final names = widget.onlineNames;
    final style = TextStyle(
      fontSize: 11,
      fontWeight: FontWeight.w600,
      color: theme.colorScheme.onSurfaceVariant,
    );
    return SizedBox(
      height: 14,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerLeft,
        child: _OnlineNamesRotator(names: names, style: style),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final allTracks = _visibleTracks;
    final visibleTracks = allTracks.take(25).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            children: [
              Text(
                'Songs',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: theme.colorScheme.onSurface,
                ),
              ),
              if (widget.onlineCount > 0) ...[
                const SizedBox(width: 8),
                Container(
                  width: 6,
                  height: 6,
                  decoration: const BoxDecoration(
                    shape: BoxShape.circle,
                    color: Colors.green,
                  ),
                ),
                const SizedBox(width: 4),
                Text(
                  '${widget.onlineCount}',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
              const SizedBox(width: 8),
              Expanded(
                child: widget.onlineCount > 0
                    ? _buildOnlineNames(theme)
                    : const SizedBox.shrink(),
              ),
              const SizedBox(width: 8),
              Text(
                '${_sourceTracks.length} tracks',
                style: TextStyle(
                  fontSize: 12,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            children: [
              for (var i = 0; i < _tabs.length; i++) ...[
                if (i > 0) const SizedBox(width: 6),
                _GenreChip(
                  label: _tabs[i],
                  selected: _selectedTab == _tabs[i],
                  onTap: () => setState(() => _selectedTab = _tabs[i]),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 8),
        if (visibleTracks.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
            child: Center(
              child: Text(
                'No songs in this category yet.',
                style: TextStyle(
                  fontSize: 12,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          )
        else
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Column(
              children: [
                for (var index = 0; index < visibleTracks.length; index++) ...[
                  if (index > 0) const SizedBox(height: 8),
                  CompactTrackRow(
                    track: visibleTracks[index],
                    albumCoverImage: resolveTrackCoverImage(
                      visibleTracks[index],
                      widget.albums,
                      widget.owners,
                    ),
                    isPlayingCurrentTrack:
                        visibleTracks[index].id == widget.currentPlayingTrackId,
                    rank: _selectedTab == _popularTab && index < 3
                        ? index + 1
                        : null,
                    showCreatedDate: _selectedTab == _newTab,
                    onTrackClick: () =>
                        widget.onPlayTrack(visibleTracks[index], allTracks),
                    onToggleDownload: () =>
                        widget.onToggleDownload(visibleTracks[index]),
                    onToggleFavorite: () =>
                        widget.onToggleFavorite(visibleTracks[index]),
                  ),
                ],
              ],
            ),
          ),
        if (allTracks.length > 25)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
            child: Center(
              child: OutlinedButton.icon(
                onPressed: widget.onBrowseAll,
                icon: const Icon(Icons.search, size: 16),
                label: Text('Browse all ${allTracks.length} songs'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: theme.colorScheme.onSurface,
                  side: BorderSide(
                    color: theme.colorScheme.onSurface.withValues(alpha: 0.12),
                  ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 18,
                    vertical: 9,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(999),
                  ),
                  textStyle: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _OnlineNamesRotator extends StatefulWidget {
  final List<String> names;
  final TextStyle style;

  const _OnlineNamesRotator({required this.names, required this.style});

  @override
  State<_OnlineNamesRotator> createState() => _OnlineNamesRotatorState();
}

class _OnlineNamesRotatorState extends State<_OnlineNamesRotator> {
  late List<String> _activeNames;
  List<String>? _pendingNames;
  int _cycle = 0;

  @override
  void initState() {
    super.initState();
    _activeNames = List.of(widget.names);
  }

  @override
  void didUpdateWidget(covariant _OnlineNamesRotator oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.names.join('|') == oldWidget.names.join('|')) return;

    if (_activeNames.isEmpty && widget.names.isNotEmpty) {
      _activeNames = List.of(widget.names);
      _pendingNames = null;
      _cycle++;
    } else {
      _pendingNames = List.of(widget.names);
    }
  }

  void _handleNext(int index, bool isLast) {
    if (!isLast || _pendingNames == null) return;
    final next = _pendingNames!;
    _pendingNames = null;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      setState(() {
        _activeNames = next;
        _cycle++;
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_activeNames.isEmpty) return const SizedBox.shrink();
    return AnimatedTextKit(
      key: ValueKey('online-names-$_cycle'),
      animatedTexts: [
        for (final name in _activeNames)
          RotateAnimatedText(
            name,
            textStyle: widget.style,
            transitionHeight: 14,
            alignment: Alignment.centerLeft,
          ),
      ],
      repeatForever: true,
      pause: const Duration(milliseconds: 900),
      onNext: _handleNext,
    );
  }
}

class _GenreChip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _GenreChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        height: 30,
        padding: const EdgeInsets.symmetric(horizontal: 13),
        decoration: BoxDecoration(
          color: selected
              ? theme.colorScheme.primary
              : theme.colorScheme.surfaceVariant,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: selected
                ? theme.colorScheme.primary
                : theme.colorScheme.onSurface.withValues(alpha: 0.08),
          ),
          boxShadow: selected
              ? [
                  BoxShadow(
                    color: theme.colorScheme.primary.withValues(alpha: 0.25),
                    blurRadius: 8,
                    offset: const Offset(0, 2),
                  ),
                ]
              : null,
        ),
        alignment: Alignment.center,
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: selected
                ? theme.colorScheme.onPrimary
                : theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}
