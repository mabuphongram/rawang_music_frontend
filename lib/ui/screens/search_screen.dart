import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:rawang_melodies/data/local/entity/entities.dart';
import 'package:rawang_melodies/ui/components/compact_track_row.dart';
import 'package:rawang_melodies/ui/components/track_cover.dart';
import 'package:rawang_melodies/viewmodels/music_view_model.dart';

class SearchScreen extends StatefulWidget {
  final VoidCallback? onClose;

  const SearchScreen({super.key, this.onClose});

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  final _controller = TextEditingController();
  final _focusNode = FocusNode();
  String _query = '';
  String _selectedGenre = 'All';
  bool _karaokeOnly = false;

  @override
  void dispose() {
    _controller.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  List<String> _genres(List<TrackEntity> tracks) {
    final genres = <String>{};
    for (final track in tracks) {
      final genre = track.genre.trim();
      if (genre.isNotEmpty) genres.add(genre);
    }
    return ['All', ...genres];
  }

  List<TrackEntity> _filterTracks(List<TrackEntity> tracks) {
    final q = _query.trim().toLowerCase();
    return tracks.where((track) {
      if (_selectedGenre != 'All' && track.genre != _selectedGenre) {
        return false;
      }
      if (_karaokeOnly && !track.hasKaraoke) return false;
      if (q.isEmpty) return true;
      return track.title.toLowerCase().contains(q) ||
          track.artistName.toLowerCase().contains(q) ||
          track.albumName.toLowerCase().contains(q) ||
          track.rawangTitle.toLowerCase().contains(q) ||
          track.lyrics.toLowerCase().contains(q);
    }).toList();
  }

  List<OwnerEntity> _filterOwners(List<OwnerEntity> owners) {
    final q = _query.trim().toLowerCase();
    if (q.isEmpty) return const [];
    return owners
        .where((owner) => owner.name.toLowerCase().contains(q))
        .toList();
  }

  List<AlbumEntity> _filterAlbums(List<AlbumEntity> albums) {
    final q = _query.trim().toLowerCase();
    if (q.isEmpty) return const [];
    return albums
        .where(
          (album) =>
              album.title.toLowerCase().contains(q) ||
              album.ownerName.toLowerCase().contains(q),
        )
        .toList();
  }

  void _closeSearch() {
    FocusScope.of(context).unfocus();
    final onClose = widget.onClose;
    if (onClose != null) {
      onClose();
    } else {
      Navigator.of(context).pop();
    }
  }

  void _selectAlbum(AlbumEntity album) {
    final viewModel = context.read<MusicViewModel>();
    _closeSearch();
    viewModel.selectTab(AppTab.albums);
    viewModel.selectAlbum(album);
  }

  void _selectOwner(OwnerEntity owner) {
    final viewModel = context.read<MusicViewModel>();
    _closeSearch();
    viewModel.setOwnerNameFilter(owner.name);
    viewModel.selectTab(AppTab.albums);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final viewModel = context.watch<MusicViewModel>();
    final genres = _genres(viewModel.tracks);
    final filteredTracks = _filterTracks(viewModel.tracks);
    final filteredOwners = _filterOwners(viewModel.owners);
    final filteredAlbums = _filterAlbums(viewModel.albums);

    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 8, 8),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _controller,
                      focusNode: _focusNode,
                      autofocus: true,
                      textInputAction: TextInputAction.search,
                      onChanged: (value) => setState(() => _query = value),
                      style: TextStyle(
                        fontSize: 14,
                        color: theme.colorScheme.onSurface,
                      ),
                      decoration: InputDecoration(
                        hintText: 'Search songs, artists, lyrics, albums...',
                        hintStyle: TextStyle(
                          color: theme.colorScheme.onSurfaceVariant,
                          fontSize: 13,
                        ),
                        prefixIcon: Icon(
                          Icons.search,
                          size: 20,
                          color: theme.colorScheme.primary,
                        ),
                        suffixIcon: _query.isEmpty
                            ? null
                            : IconButton(
                                tooltip: 'Clear search',
                                icon: const Icon(Icons.close, size: 18),
                                onPressed: () {
                                  _controller.clear();
                                  setState(() => _query = '');
                                  _focusNode.requestFocus();
                                },
                              ),
                        filled: true,
                        fillColor: theme.colorScheme.surfaceVariant,
                        contentPadding: const EdgeInsets.symmetric(
                          vertical: 12,
                        ),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(999),
                          borderSide: BorderSide.none,
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(999),
                          borderSide: BorderSide(
                            color: theme.colorScheme.onSurface.withValues(
                              alpha: 0.08,
                            ),
                          ),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(999),
                          borderSide: BorderSide(
                            color: theme.colorScheme.primary,
                            width: 1.2,
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 2),
                  TextButton(
                    onPressed: _closeSearch,
                    child: Text(
                      'Cancel',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: theme.colorScheme.primary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Container(
              decoration: BoxDecoration(
                border: Border(
                  top: BorderSide(
                    color: theme.colorScheme.onSurface.withValues(alpha: 0.06),
                  ),
                  bottom: BorderSide(
                    color: theme.colorScheme.onSurface.withValues(alpha: 0.06),
                  ),
                ),
              ),
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(
                  children: [
                    _SearchChip(
                      label: 'Karaoke Only',
                      icon: Icons.mic_none_rounded,
                      selected: _karaokeOnly,
                      onTap: () => setState(() => _karaokeOnly = !_karaokeOnly),
                    ),
                    const SizedBox(width: 6),
                    for (var i = 0; i < genres.length; i++) ...[
                      if (i > 0) const SizedBox(width: 6),
                      _SearchChip(
                        label: genres[i],
                        selected: _selectedGenre == genres[i],
                        onTap: () => setState(() => _selectedGenre = genres[i]),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            Expanded(
              child: CustomScrollView(
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                slivers: [
                  if (filteredOwners.isNotEmpty || filteredAlbums.isNotEmpty)
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (filteredOwners.isNotEmpty) ...[
                              _ResultLabel(label: 'Artists'),
                              const SizedBox(height: 7),
                              _OwnerChips(
                                owners: filteredOwners,
                                onSelect: _selectOwner,
                              ),
                              const SizedBox(height: 12),
                            ],
                            if (filteredAlbums.isNotEmpty) ...[
                              _ResultLabel(label: 'Albums'),
                              const SizedBox(height: 7),
                              _AlbumChips(
                                albums: filteredAlbums,
                                onSelect: _selectAlbum,
                              ),
                              const SizedBox(height: 12),
                            ],
                          ],
                        ),
                      ),
                    ),
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
                      child: Text(
                        'Songs (${filteredTracks.length})',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.6,
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ),
                  if (filteredTracks.isEmpty)
                    SliverFillRemaining(
                      hasScrollBody: false,
                      child: Center(
                        child: Padding(
                          padding: const EdgeInsets.all(32),
                          child: Text(
                            _query.trim().isEmpty
                                ? 'No songs match these filters.'
                                : 'No matching songs found for "$_query".',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 12,
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ),
                    )
                  else
                    SliverPadding(
                      padding: const EdgeInsets.fromLTRB(12, 0, 12, 24),
                      sliver: SliverList(
                        delegate: SliverChildBuilderDelegate((context, index) {
                          final track = filteredTracks[index];
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: CompactTrackRow(
                              track: track,
                              albumCoverImage: resolveTrackCoverImage(
                                track,
                                viewModel.albums,
                                viewModel.owners,
                              ),
                              isPlayingCurrentTrack:
                                  track.id ==
                                  viewModel
                                      .playerEngine
                                      .playerState
                                      .currentTrack
                                      ?.id,
                              onTrackClick: () => viewModel.playTrack(
                                track,
                                playlistContext: filteredTracks,
                              ),
                              onToggleDownload: () =>
                                  viewModel.toggleDownload(track),
                              onToggleFavorite: () =>
                                  viewModel.toggleFavorite(track),
                            ),
                          );
                        }, childCount: filteredTracks.length),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SearchChip extends StatelessWidget {
  final String label;
  final IconData? icon;
  final bool selected;
  final VoidCallback onTap;

  const _SearchChip({
    required this.label,
    required this.selected,
    required this.onTap,
    this.icon,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        height: 30,
        padding: const EdgeInsets.symmetric(horizontal: 12),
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
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(
                icon,
                size: 12,
                color: selected
                    ? theme.colorScheme.onPrimary
                    : theme.colorScheme.onSurfaceVariant,
              ),
              const SizedBox(width: 4),
            ],
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: selected
                    ? theme.colorScheme.onPrimary
                    : theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ResultLabel extends StatelessWidget {
  final String label;

  const _ResultLabel({required this.label});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Text(
      label.toUpperCase(),
      style: TextStyle(
        fontSize: 10,
        fontWeight: FontWeight.w800,
        letterSpacing: 0.8,
        color: theme.colorScheme.onSurfaceVariant,
      ),
    );
  }
}

class _OwnerChips extends StatelessWidget {
  final List<OwnerEntity> owners;
  final void Function(OwnerEntity) onSelect;

  const _OwnerChips({required this.owners, required this.onSelect});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          for (var i = 0; i < owners.length; i++) ...[
            if (i > 0) const SizedBox(width: 6),
            _ResultChip(
              icon: Icons.person_outline,
              label: owners[i].name,
              color: theme.colorScheme.primary,
              onTap: () => onSelect(owners[i]),
            ),
          ],
        ],
      ),
    );
  }
}

class _AlbumChips extends StatelessWidget {
  final List<AlbumEntity> albums;
  final void Function(AlbumEntity) onSelect;

  const _AlbumChips({required this.albums, required this.onSelect});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          for (var i = 0; i < albums.length; i++) ...[
            if (i > 0) const SizedBox(width: 6),
            _ResultChip(
              icon: albums[i].isPremium
                  ? Icons.lock_outline
                  : Icons.album_outlined,
              label: albums[i].title,
              color: albums[i].isPremium
                  ? const Color(0xFFF5A623)
                  : theme.colorScheme.primary,
              onTap: () => onSelect(albums[i]),
            ),
          ],
        ],
      ),
    );
  }
}

class _ResultChip extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;

  const _ResultChip({
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return GestureDetector(
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(maxWidth: 190),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          color: theme.colorScheme.surfaceVariant,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: theme.colorScheme.onSurface.withValues(alpha: 0.08),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 14, color: color),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: theme.colorScheme.onSurface,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
