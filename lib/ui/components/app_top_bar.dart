import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:rawang_melodies/data/local/entity/entities.dart';
import 'package:rawang_melodies/data/remote/api_service.dart';

class AppTopBar extends StatelessWidget {
  final UserEntity? user;
  final VoidCallback onSearchTap;
  final VoidCallback onProfileTap;

  const AppTopBar({
    super.key,
    required this.onSearchTap,
    required this.onProfileTap,
    this.user,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              button: true,
              label: 'Search songs and artists',
              child: GestureDetector(
                onTap: onSearchTap,
                child: Container(
                  height: 38,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.7),
                    ),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.search, size: 18, color: Colors.white),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          'Search songs, artists...',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            color: Colors.white.withValues(alpha: 0.92),
                            shadows: const [
                              Shadow(color: Colors.black54, blurRadius: 6),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 10),
          Semantics(
            button: true,
            label: user == null ? 'Log in' : 'Account: ${user!.name}',
            child: GestureDetector(
              onTap: onProfileTap,
              child: _ProfileAvatar(user: user),
            ),
          ),
        ],
      ),
    );
  }
}

class _ProfileAvatar extends StatelessWidget {
  final UserEntity? user;

  const _ProfileAvatar({required this.user});

  @override
  Widget build(BuildContext context) {
    final avatarUrl = user?.avatarUrl == null || user!.avatarUrl.isEmpty
        ? ''
        : ApiService.resolveMediaUrl(user!.avatarUrl);
    final initial = user?.name.trim().isNotEmpty == true
        ? user!.name.trim().characters.first.toUpperCase()
        : '?';

    final Widget avatar = user == null
        ? const Icon(Icons.person_outline, size: 21, color: Colors.white)
        : avatarUrl.isEmpty
        ? Center(
            child: Text(
              initial,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 14,
                fontWeight: FontWeight.w900,
                shadows: [Shadow(color: Colors.black54, blurRadius: 6)],
              ),
            ),
          )
        : CachedNetworkImage(
            imageUrl: avatarUrl,
            fit: BoxFit.cover,
            memCacheWidth: 108,
            placeholder: (context, url) => const SizedBox.shrink(),
            errorWidget: (context, url, error) => Center(
              child: Text(
                initial,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 14,
                  fontWeight: FontWeight.w900,
                  shadows: [Shadow(color: Colors.black54, blurRadius: 6)],
                ),
              ),
            ),
          );

    return Stack(
      clipBehavior: Clip.none,
      children: [
        Container(
          width: 36,
          height: 36,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(
              color: Colors.white.withValues(alpha: 0.8),
              width: 1.2,
            ),
          ),
          child: avatar,
        ),
        if (user != null)
          Positioned(
            right: -1,
            top: -1,
            child: Container(
              width: 10,
              height: 10,
              decoration: BoxDecoration(
                color: const Color(0xFF34D399),
                shape: BoxShape.circle,
                border: Border.all(
                  color: Colors.black.withValues(alpha: 0.45),
                  width: 1.5,
                ),
              ),
            ),
          ),
      ],
    );
  }
}
