import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:rawang_melodies/data/local/entity/entities.dart';
import 'package:rawang_melodies/data/remote/api_service.dart';

class CompactTrackRow extends StatelessWidget {
  final TrackEntity track;
  final String? albumCoverImage;
  final bool isPlayingCurrentTrack;
  final int? rank;
  final bool showCreatedDate;
  final VoidCallback onTrackClick;
  final VoidCallback onToggleDownload;
  final VoidCallback onToggleFavorite;
  final VoidCallback onShare;

  const CompactTrackRow({
    super.key,
    required this.track,
    required this.onTrackClick,
    required this.onToggleDownload,
    required this.onToggleFavorite,
    required this.onShare,
    this.albumCoverImage,
    this.isPlayingCurrentTrack = false,
    this.rank,
    this.showCreatedDate = false,
  });

  String _formatDuration(int seconds) {
    final mins = seconds ~/ 60;
    final secs = seconds % 60;
    return '$mins:${secs.toString().padLeft(2, '0')}';
  }

  String _formatCreatedDate() {
    final date = track.createdDate;
    if (date == null) return _formatDuration(track.durationSeconds);
    return DateFormat.yMMMd().format(date.toLocal());
  }

  String? _rankLabel() {
    switch (rank) {
      case 1:
        return '1st';
      case 2:
        return '2nd';
      case 3:
        return '3rd';
      default:
        return null;
    }
  }

  List<Color> _rankColors() {
    switch (rank) {
      case 1:
        return const [Color(0xFFFDE047), Color(0xFFF59E0B)];
      case 2:
        return const [Color(0xFFFFFFFF), Color(0xFFA3A3A3)];
      default:
        return const [Color(0xFFFDBA74), Color(0xFFB45309)];
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final coverUrl = albumCoverImage == null || albumCoverImage!.isEmpty
        ? ''
        : ApiService.resolveMediaUrl(albumCoverImage!);
    final rankLabel = _rankLabel();

    return Material(
      color: isPlayingCurrentTrack
          ? theme.colorScheme.primaryContainer.withValues(alpha: 0.4)
          : theme.colorScheme.surface,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTrackClick,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            children: [
              SizedBox(
                width: rankLabel == null ? 52 : 60,
                height: 48,
                child: Stack(
                  clipBehavior: Clip.none,
                  alignment: Alignment.center,
                  children: [
                    Container(
                      width: 46,
                      height: 46,
                      margin: EdgeInsets.only(left: rankLabel == null ? 0 : 8),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: theme.colorScheme.surfaceVariant,
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: coverUrl.isEmpty
                          ? _CoverFallback(track: track)
                          : CachedNetworkImage(
                              imageUrl: coverUrl,
                              fit: BoxFit.cover,
                              memCacheWidth: 140,
                              placeholder: (context, url) => Container(
                                color: theme.colorScheme.surfaceVariant,
                              ),
                              errorWidget: (context, url, error) =>
                                  _CoverFallback(track: track),
                            ),
                    ),
                    if (isPlayingCurrentTrack)
                      Container(
                        width: 46,
                        height: 46,
                        margin: EdgeInsets.only(
                          left: rankLabel == null ? 0 : 8,
                        ),
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: Colors.black.withValues(alpha: 0.4),
                        ),
                        child: const Icon(
                          Icons.graphic_eq,
                          color: Colors.white,
                          size: 22,
                        ),
                      ),
                    if (rankLabel != null)
                      Positioned(
                        left: -2,
                        top: 15,
                        child: Transform.rotate(
                          angle: -0.18,
                          child: Container(
                            padding: const EdgeInsets.fromLTRB(8, 2, 5, 2),
                            decoration: BoxDecoration(
                              gradient: LinearGradient(colors: _rankColors()),
                              borderRadius: const BorderRadius.only(
                                topRight: Radius.circular(2),
                                bottomRight: Radius.circular(2),
                              ),
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withValues(alpha: 0.35),
                                  blurRadius: 4,
                                  offset: const Offset(0, 2),
                                ),
                              ],
                            ),
                            child: Text(
                              rankLabel,
                              style: const TextStyle(
                                color: Colors.black,
                                fontSize: 8,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      track.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: isPlayingCurrentTrack
                            ? theme.colorScheme.primary
                            : theme.colorScheme.onSurface,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            '${track.artistName}  •  ${showCreatedDate ? _formatCreatedDate() : _formatDuration(track.durationSeconds)}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11.5,
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                        if (track.lyrics.trim().isNotEmpty)
                          const _LyricsBadge(),
                        if (track.hasKaraoke) const _KaraokeBadge(),
                      ],
                    ),
                  ],
                ),
              ),
              PopupMenuButton<_TrackAction>(
                tooltip: 'More options',
                icon: Icon(
                  Icons.more_vert,
                  size: 19,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
                padding: EdgeInsets.zero,
                onSelected: (action) {
                  switch (action) {
                    case _TrackAction.download:
                      onToggleDownload();
                      break;
                    case _TrackAction.favorite:
                      onToggleFavorite();
                      break;
                    case _TrackAction.share:
                      onShare();
                      break;
                  }
                },
                itemBuilder: (context) => [
                  PopupMenuItem(
                    value: _TrackAction.download,
                    child: _MenuRow(
                      icon: track.isDownloaded
                          ? Icons.download_done
                          : Icons.download,
                      label: track.isDownloaded
                          ? 'Remove download'
                          : 'Download offline',
                    ),
                  ),
                  PopupMenuItem(
                    value: _TrackAction.favorite,
                    child: _MenuRow(
                      icon: track.isFavorite
                          ? Icons.favorite
                          : Icons.favorite_border,
                      label: track.isFavorite
                          ? 'Remove favorite'
                          : 'Add to favorites',
                    ),
                  ),
                  const PopupMenuItem(
                    value: _TrackAction.share,
                    child: _MenuRow(icon: Icons.share_outlined, label: 'Share'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

enum _TrackAction { download, favorite, share }

class _LyricsBadge extends StatelessWidget {
  const _LyricsBadge();

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final background = isDark
        ? const Color(0xFF4A1030)
        : const Color(0xFFFCE4EC);
    final foreground = isDark
        ? const Color(0xFFFFB3D1)
        : const Color(0xFFAD1457);
    return Container(
      margin: const EdgeInsets.only(left: 8),
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(3),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.lyrics_outlined, size: 9, color: foreground),
          const SizedBox(width: 2),
          Text(
            'Lyrics',
            style: TextStyle(
              fontSize: 9,
              fontWeight: FontWeight.bold,
              color: foreground,
            ),
          ),
        ],
      ),
    );
  }
}

class _KaraokeBadge extends StatelessWidget {
  const _KaraokeBadge();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      margin: const EdgeInsets.only(left: 4),
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
      decoration: BoxDecoration(
        color: theme.colorScheme.tertiaryContainer,
        borderRadius: BorderRadius.circular(3),
      ),
      child: Text(
        '🎤 Karaoke',
        style: TextStyle(
          fontSize: 9,
          fontWeight: FontWeight.bold,
          color: theme.colorScheme.onTertiaryContainer,
        ),
      ),
    );
  }
}

class _MenuRow extends StatelessWidget {
  final IconData icon;
  final String label;

  const _MenuRow({required this.icon, required this.label});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [Icon(icon, size: 18), const SizedBox(width: 10), Text(label)],
    );
  }
}

class _CoverFallback extends StatelessWidget {
  final TrackEntity track;

  const _CoverFallback({required this.track});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final initial = track.title.trim().isEmpty
        ? '?'
        : track.title.trim().characters.first.toUpperCase();
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            theme.colorScheme.primary.withValues(alpha: 0.75),
            theme.colorScheme.secondary.withValues(alpha: 0.65),
          ],
        ),
      ),
      alignment: Alignment.center,
      child: Text(
        initial,
        style: const TextStyle(
          color: Colors.black,
          fontSize: 18,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }
}
