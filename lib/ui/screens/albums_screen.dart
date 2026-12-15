import 'package:flutter/material.dart';
import 'package:rawang_melodies/data/local/entity/entities.dart';
import 'package:rawang_melodies/ui/components/album_card.dart';

class AlbumsScreen extends StatelessWidget {
  final List<AlbumEntity> albums;
  final List<TrackEntity> tracks;
  final String searchQuery;
  final String selectedOwnerFilter;
  final bool Function(AlbumEntity) isAlbumPurchased;
  final void Function(String) onSearchQueryChange;
  final void Function(String) onOwnerFilterChange;
  final void Function(AlbumEntity) onSelectAlbum;
  final Future<void> Function() onRefresh;

  const AlbumsScreen({
    super.key,
    required this.albums,
    required this.tracks,
    required this.searchQuery,
    required this.selectedOwnerFilter,
    required this.isAlbumPurchased,
    required this.onSearchQueryChange,
    required this.onOwnerFilterChange,
    required this.onSelectAlbum,
    required this.onRefresh,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: 12),
          TextField(
            onChanged: onSearchQueryChange,
            decoration: InputDecoration(
              hintText: "Search album title, singer, or organization...",
              prefixIcon: const Icon(Icons.search),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
              ),
              contentPadding: const EdgeInsets.symmetric(horizontal: 16),
            ),
          ),
          const SizedBox(height: 12),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _buildFilterChip(
                  context,
                  "All (${albums.length})",
                  "ALL",
                  null,
                ),
                const SizedBox(width: 8),
                _buildFilterChip(
                  context,
                  "Singers",
                  OwnerType.singer.name,
                  Icons.mic,
                ),
                const SizedBox(width: 8),
                _buildFilterChip(
                  context,
                  "Organizations",
                  OwnerType.organization.name,
                  Icons.corporate_fare,
                ),
                const SizedBox(width: 8),
                _buildFilterChip(
                  context,
                  "Title Collections",
                  OwnerType.anonymous.name,
                  Icons.music_note,
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Expanded(
            child: RefreshIndicator(
              onRefresh: onRefresh,
              child: albums.isEmpty
                  ? LayoutBuilder(
                      builder: (context, constraints) {
                        return SingleChildScrollView(
                          physics: const AlwaysScrollableScrollPhysics(),
                          child: ConstrainedBox(
                            constraints: BoxConstraints(
                              minHeight: constraints.maxHeight,
                            ),
                            child: Center(
                              child: Text(
                                "No albums found for this filter.",
                                style: TextStyle(
                                  fontSize: 14,
                                  color: theme.colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ),
                          ),
                        );
                      },
                    )
                  : GridView.builder(
                      physics: const AlwaysScrollableScrollPhysics(),
                      padding: const EdgeInsets.only(bottom: 90),
                      gridDelegate:
                          const SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: 2,
                            mainAxisSpacing: 12,
                            crossAxisSpacing: 12,
                            childAspectRatio: 0.70,
                          ),
                      itemCount: albums.length,
                      itemBuilder: (context, index) {
                        final album = albums[index];
                        final count = tracks
                            .where((t) => t.albumIds.contains(album.id))
                            .length;
                        return AlbumCard(
                          album: album,
                          trackCount: count,
                          isPurchased: isAlbumPurchased(album),
                          onClick: () => onSelectAlbum(album),
                        );
                      },
                    ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFilterChip(
    BuildContext context,
    String label,
    String filter,
    IconData? icon,
  ) {
    final theme = Theme.of(context);
    final bool isSelected = selectedOwnerFilter == filter;
    return ChoiceChip(
      label: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(
              icon,
              size: 16,
              color: isSelected
                  ? Colors.black
                  : theme.colorScheme.onSurfaceVariant,
            ),
            const SizedBox(width: 4),
          ],
          Text(label),
        ],
      ),
      selected: isSelected,
      selectedColor: theme.colorScheme.primary,
      backgroundColor: theme.colorScheme.surfaceVariant,
      elevation: isSelected ? 3 : 0,
      pressElevation: isSelected ? 3 : 0,
      shadowColor: theme.colorScheme.primary.withValues(alpha: 0.5),
      selectedShadowColor: theme.colorScheme.primary.withValues(alpha: 0.5),
      labelStyle: TextStyle(
        color: isSelected ? Colors.black : theme.colorScheme.onSurface,
        fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
      ),
      onSelected: (_) {
        onOwnerFilterChange(filter);
      },
    );
  }
}
