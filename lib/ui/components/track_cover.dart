import 'package:rawang_melodies/data/local/entity/entities.dart';

String? resolveTrackCoverImage(
  TrackEntity track,
  List<AlbumEntity> albums,
  List<OwnerEntity> owners,
) {
  final singerOwned =
      track.ownerType.toLowerCase() == OwnerType.singer.name ||
      track.ownerType.isEmpty;
  if (singerOwned) {
    final artistKey = track.artistName.trim().toLowerCase();
    for (final owner in owners) {
      if (owner.ownerType == OwnerType.singer.name &&
          owner.avatarUrl.isNotEmpty &&
          owner.name.trim().toLowerCase() == artistKey) {
        return owner.avatarUrl;
      }
    }
  }

  for (final album in albums) {
    if (album.id == track.albumId || track.albumIds.contains(album.id)) {
      if (album.coverImage.isNotEmpty) return album.coverImage;
    }
  }
  for (final album in albums) {
    if (album.title == track.albumName && album.coverImage.isNotEmpty) {
      return album.coverImage;
    }
  }
  return null;
}
