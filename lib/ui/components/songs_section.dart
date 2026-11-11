import 'package:flutter/material.dart';
import 'package:rawang_melodies/data/local/entity/entities.dart';
import 'package:rawang_melodies/ui/components/compact_track_row.dart';
import 'package:rawang_melodies/ui/components/track_cover.dart';

class SongsSection extends StatefulWidget {
  final List<TrackEntity> tracks;
  final List<TrackEntity> popularTracks;
  final List<AlbumEntity> albums;
  final List<OwnerEntity> owners;
  final String? currentPlayingTrackId;
  final int onlineCount;
  final void Function(TrackEntity, List<TrackEntity>) onPlayTrack;
  final void Function(TrackEntity) onToggleDownload;
  final void Function(TrackEntity) onToggleFavorite;
  final void Function(TrackEntity) onShare;
  final VoidCallback onBrowseAll;

  const SongsSection({
    super.key,
    required this.tracks,
    required this.popularTracks,
    required this.albums,
    required this.owners,
    required this.currentPlayingTrackId,
    required this.onlineCount,
    required this.onPlayTrack,
    required this.onToggleDownload,
    required this.onToggleFavorite,
    required this.onShare,
    required this.onBrowseAll,
  });

  @override
  State<SongsSection> createState() => _SongsSectionState();
}

class _SongsSectionState extends State<SongsSection> {
  static const String _newTab = 'New';
  static const String _popularTab = 'Popular';
  String _selectedTab = _popularTab;

  List<TrackEntity> get _sourceTracks =>
      widget.tracks.isNotEmpty ? widget.tracks : widget.popularTracks;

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
    final source = _sourceTracks;
    List<TrackEntity> list;
    if (_selectedTab == _newTab || _selectedTab == _popularTab) {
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
              const Spacer(),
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
          ListView.separated(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            physics: const NeverScrollableScrollPhysics(),
            shrinkWrap: true,
            itemCount: visibleTracks.length,
            separatorBuilder: (_, index) => const SizedBox(height: 8),
            itemBuilder: (context, index) {
              final track = visibleTracks[index];
              return CompactTrackRow(
                track: track,
                albumCoverImage: resolveTrackCoverImage(
                  track,
                  widget.albums,
                  widget.owners,
                ),
                isPlayingCurrentTrack: track.id == widget.currentPlayingTrackId,
                rank: _selectedTab == _popularTab && index < 3
                    ? index + 1
                    : null,
                showCreatedDate: _selectedTab == _newTab,
                onTrackClick: () => widget.onPlayTrack(track, allTracks),
                onToggleDownload: () => widget.onToggleDownload(track),
                onToggleFavorite: () => widget.onToggleFavorite(track),
                onShare: () => widget.onShare(track),
              );
            },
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
