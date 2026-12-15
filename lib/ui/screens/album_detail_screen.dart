import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:rawang_melodies/data/local/entity/entities.dart';
import 'package:rawang_melodies/data/remote/api_service.dart';
import 'package:rawang_melodies/ui/components/album_card.dart';
import 'package:rawang_melodies/ui/components/track_list_item.dart';
import 'package:url_launcher/url_launcher.dart';

class AlbumDetailScreen extends StatelessWidget {
  final AlbumEntity album;
  final List<TrackEntity> tracks;
  final List<OwnerEntity> owners;
  final String? currentPlayingTrackId;
  final VoidCallback onBack;
  final void Function(TrackEntity, List<TrackEntity>) onPlayTrack;
  final VoidCallback onPlayAll;
  final VoidCallback onPurchaseAlbum;
  final void Function(TrackEntity) onToggleDownload;
  final void Function(TrackEntity) onToggleFavorite;
  final bool Function(TrackEntity) isTrackLocked;
  final bool isAlbumUnlocked;
  final Future<void> Function() onRefresh;

  const AlbumDetailScreen({
    super.key,
    required this.album,
    required this.tracks,
    this.owners = const [],
    this.currentPlayingTrackId,
    required this.onBack,
    required this.onPlayTrack,
    required this.onPlayAll,
    required this.onPurchaseAlbum,
    required this.onToggleDownload,
    required this.onToggleFavorite,
    required this.isTrackLocked,
    required this.isAlbumUnlocked,
    required this.onRefresh,
  });

  void _shuffleTracks() {
    if (tracks.isEmpty) return;
    final shuffled = List<TrackEntity>.from(tracks)..shuffle();
    onPlayTrack(shuffled.first, shuffled);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isPremium = album.isPremium;
    final isPurchased = isPremium && isAlbumUnlocked;
    final isLocked = isPremium && !isAlbumUnlocked;
    final actionBackground = isLocked
        ? const Color.fromARGB(255, 245, 191, 14)
        : theme.colorScheme.surfaceContainerHighest;
    final actionForeground = isLocked
        ? const Color.fromARGB(255, 26, 19, 3)
        : theme.colorScheme.primary;
    final canHaveSocialLinks =
        album.ownerType == OwnerType.singer.name ||
        album.ownerType == OwnerType.organization.name;
    OwnerEntity? socialOwner;
    if (canHaveSocialLinks) {
      for (final owner in owners) {
        if (owner.name == album.ownerName &&
            owner.ownerType == album.ownerType) {
          socialOwner = owner;
          break;
        }
      }
    }

    return Column(
      children: [
        const SizedBox(height: 12),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            children: [
              IconButton(icon: const Icon(Icons.arrow_back), onPressed: onBack),
              // Text(
              //   "RvwÃ ng ZaywÃ rÃ¬ V1.0.0",
              //   style: TextStyle(
              //     fontSize: 18,
              //     fontWeight: FontWeight.bold,
              //     color: theme.colorScheme.onBackground,
              //   ),
              // ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Expanded(
          child: RefreshIndicator(
            onRefresh: onRefresh,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.symmetric(horizontal: 16),
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Builder(
                      builder: (context) {
                        final imageUrl = ApiService.resolveMediaUrl(
                          album.coverImage,
                        );
                        return ClipRRect(
                          borderRadius: BorderRadius.circular(16),
                          child: imageUrl.isEmpty
                              ? Container(
                                  width: 110,
                                  height: 110,
                                  color: Colors.grey.shade800,
                                  child: const Center(
                                    child: Icon(
                                      Icons.album,
                                      size: 40,
                                      color: Colors.white54,
                                    ),
                                  ),
                                )
                              : CachedNetworkImage(
                                  imageUrl: imageUrl,
                                  width: 110,
                                  height: 110,
                                  fit: BoxFit.cover,
                                  memCacheWidth: 220,
                                  placeholder: (context, url) => Container(
                                    width: 110,
                                    height: 110,
                                    color: Colors.grey.shade800,
                                    child: const Center(
                                      child: CircularProgressIndicator(),
                                    ),
                                  ),
                                  errorWidget: (context, url, error) =>
                                      Container(
                                        width: 110,
                                        height: 110,
                                        color: Colors.grey.shade800,
                                        child: const Center(
                                          child: Icon(
                                            Icons.album,
                                            size: 40,
                                            color: Colors.white54,
                                          ),
                                        ),
                                      ),
                                  fadeInDuration: const Duration(
                                    milliseconds: 200,
                                  ),
                                ),
                        );
                      },
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            album.title,
                            style: TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.bold,
                              color: theme.colorScheme.onBackground,
                            ),
                          ),
                          const SizedBox(height: 4),
                          AlbumTierBadge(
                            isPremium: isPremium,
                            isPurchased: isPurchased,
                          ),
                          Text(
                            album.ownerName,
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w500,
                              color: theme.colorScheme.primary,
                            ),
                          ),
                          Row(
                            children: [
                              Text(
                                "${tracks.length} tracks",
                                style: TextStyle(
                                  fontSize: 12,
                                  color: theme.colorScheme.onBackground
                                      .withOpacity(0.7),
                                ),
                              ),
                              if (socialOwner != null &&
                                  socialOwner.socialLinks.hasAny) ...[
                                const SizedBox(width: 8),
                                Text(
                                  '|',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: theme.colorScheme.onBackground
                                        .withOpacity(0.4),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                _OwnerSocialIcons(
                                  links: socialOwner.socialLinks,
                                ),
                              ],
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Text(
                  album.description,
                  style: TextStyle(
                    fontSize: 13,
                    color: theme.colorScheme.onSurfaceVariant,
                    height: 1.4,
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: ElevatedButton.icon(
                        onPressed: isLocked ? onPurchaseAlbum : onPlayAll,
                        icon: Icon(isLocked ? Icons.lock : Icons.play_arrow),
                        label: Text(isLocked ? 'Buy Album' : 'Play All'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: actionBackground,
                          foregroundColor: actionForeground,
                          elevation: 6,
                          shadowColor: Colors.black.withValues(alpha: 0.45),
                          side: isLocked
                              ? BorderSide.none
                              : const BorderSide(
                                  color: Colors.white,
                                  width: 1.5,
                                ),
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: ElevatedButton.icon(
                        onPressed: isLocked ? onPurchaseAlbum : _shuffleTracks,
                        icon: const Icon(Icons.shuffle),
                        label: const Text('Shuffle'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: actionBackground,
                          foregroundColor: actionForeground,
                          elevation: 6,
                          shadowColor: Colors.black.withValues(alpha: 0.45),
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 20),
                Text(
                  "Tracks in Album",
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: theme.colorScheme.onBackground,
                  ),
                ),
                const SizedBox(height: 8),
                ...tracks.map(
                  (track) => Padding(
                    padding: const EdgeInsets.only(bottom: 8.0),
                    child: TrackListItem(
                      track: track,
                      isPlayingCurrentTrack: track.id == currentPlayingTrackId,
                      isLocked: isTrackLocked(track),
                      onTrackClick: () => onPlayTrack(track, tracks),
                      onToggleDownload: () => onToggleDownload(track),
                      onToggleFavorite: () => onToggleFavorite(track),
                    ),
                  ),
                ),
                const SizedBox(height: 90),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _OwnerSocialIcons extends StatelessWidget {
  final SocialLinks links;

  const _OwnerSocialIcons({required this.links});

  Future<void> _launchUrl(String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null) return;
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final icons = <Widget>[];

    void add({required Widget button}) {
      if (icons.isNotEmpty) icons.add(const SizedBox(width: 6));
      icons.add(button);
    }

    if (links.youtube.isNotEmpty) {
      add(
        button: SocialLinkButton(
          tooltip: 'YouTube',
          color: const Color(0xFFFF0000),
          icon: Icons.play_arrow_rounded,
          iconSize: 12,
          onTap: () => _launchUrl(links.youtube),
        ),
      );
    }
    if (links.facebook.isNotEmpty) {
      add(
        button: SocialLinkButton(
          tooltip: 'Facebook',
          color: const Color(0xFF1877F2),
          text: 'f',
          onTap: () => _launchUrl(links.facebook),
        ),
      );
    }
    if (links.tiktok.isNotEmpty) {
      add(
        button: SocialLinkButton(
          tooltip: 'TikTok',
          color: Colors.black,
          icon: Icons.tiktok,
          iconSize: 9,
          border: Border.all(
            color: theme.colorScheme.onSurface.withValues(alpha: 0.15),
          ),
          onTap: () => _launchUrl(links.tiktok),
        ),
      );
    }

    return Row(mainAxisSize: MainAxisSize.min, children: icons);
  }
}

class SocialLinkButton extends StatelessWidget {
  final String tooltip;
  final Color color;
  final IconData? icon;
  final String? text;
  final double iconSize;
  final BoxBorder? border;
  final VoidCallback onTap;

  const SocialLinkButton({
    super.key,
    required this.tooltip,
    required this.color,
    required this.onTap,
    this.icon,
    this.text,
    this.iconSize = 11,
    this.border,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          width: 22,
          height: 22,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(8),
            border: border,
          ),
          child: Center(
            child: icon != null
                ? Icon(icon, size: iconSize, color: Colors.white)
                : Text(
                    text ?? '',
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w900,
                      fontSize: 11,
                      height: 1,
                    ),
                  ),
          ),
        ),
      ),
    );
  }
}
