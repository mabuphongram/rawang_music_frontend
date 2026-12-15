import 'dart:convert';

enum OwnerType { singer, organization, anonymous }

enum UserRole { user, artist, admin }

enum SubscriptionPlan { free, oneMonth, threeMonths, oneYear }

enum SubscriptionStatus { active, expired, pending }

class SocialLinks {
  final String youtube;
  final String facebook;
  final String tiktok;

  const SocialLinks({this.youtube = '', this.facebook = '', this.tiktok = ''});

  factory SocialLinks.fromMap(Map<String, dynamic>? map) {
    if (map == null) return const SocialLinks();
    return SocialLinks(
      youtube: (map['youtube'] ?? '').toString(),
      facebook: (map['facebook'] ?? '').toString(),
      tiktok: (map['tiktok'] ?? '').toString(),
    );
  }

  Map<String, dynamic> toMap() => {
    'youtube': youtube,
    'facebook': facebook,
    'tiktok': tiktok,
  };

  bool get hasAny =>
      youtube.isNotEmpty || facebook.isNotEmpty || tiktok.isNotEmpty;
}

class OwnerEntity {
  final String id;
  final String name;
  final String
  avatarUrl; // relative path stored in MongoDB, resolved at runtime
  final String description;
  final String ownerType; // 'singer' or 'organization'
  final String phone;
  final SocialLinks socialLinks;
  final int albumCount;
  final int trackCount;

  OwnerEntity({
    required this.id,
    required this.name,
    required this.avatarUrl,
    required this.description,
    required this.ownerType,
    this.phone = '',
    this.socialLinks = const SocialLinks(),
    this.albumCount = 0,
    this.trackCount = 0,
  });

  factory OwnerEntity.fromMap(
    Map<String, dynamic> map, {
    required String ownerType,
  }) {
    // Backend may return socialLinks as nested object or flat fields; handle both.
    SocialLinks links;
    if (map['socialLinks'] is Map) {
      links = SocialLinks.fromMap(
        (map['socialLinks'] as Map).cast<String, dynamic>(),
      );
    } else {
      links = SocialLinks(
        youtube: (map['youtube'] ?? '').toString(),
        facebook: (map['facebook'] ?? '').toString(),
        tiktok: (map['tiktok'] ?? '').toString(),
      );
    }
    return OwnerEntity(
      id: (map['id'] ?? map['_id'] ?? '').toString(),
      name: (map['name'] ?? '').toString(),
      avatarUrl: (map['avatarUrl'] ?? '').toString(),
      description: (map['description'] ?? '').toString(),
      ownerType: (map['ownerType'] ?? ownerType).toString(),
      phone: (map['phone'] ?? '').toString(),
      socialLinks: links,
      albumCount: map['albumCount'] is int
          ? map['albumCount'] as int
          : int.tryParse((map['albumCount'] ?? '0').toString()) ?? 0,
      trackCount: map['trackCount'] is int
          ? map['trackCount'] as int
          : int.tryParse((map['trackCount'] ?? '0').toString()) ?? 0,
    );
  }

  Map<String, dynamic> toMap() => {
    'id': id,
    'name': name,
    'avatarUrl': avatarUrl,
    'description': description,
    'ownerType': ownerType,
    'phone': phone,
    'youtube': socialLinks.youtube,
    'facebook': socialLinks.facebook,
    'tiktok': socialLinks.tiktok,
    'albumCount': albumCount,
    'trackCount': trackCount,
  };
}

class AlbumEntity {
  final String id;
  final String title;
  final String ownerType;
  final String ownerName;
  final String coverImage; // relative Minio path, e.g. albums/abc/cover.png
  final int releaseYear;
  final String description;
  final bool isPremium;
  final double price;
  final int trackCount;
  final int order;
  final List<String> trackOrder;

  AlbumEntity({
    required this.id,
    required this.title,
    required this.ownerType,
    required this.ownerName,
    required this.coverImage,
    required this.releaseYear,
    required this.description,
    this.isPremium = false,
    this.price = 0,
    required this.trackCount,
    this.order = 0,
    this.trackOrder = const [],
  });

  factory AlbumEntity.fromMap(Map<String, dynamic> map) {
    final rawPremium = map['isPremium'];
    return AlbumEntity(
      id: map['id'],
      title: map['title'],
      ownerType: map['ownerType'],
      ownerName: map['ownerName'],
      coverImage: map['coverImage'] ?? map['coverResName'] ?? '',
      releaseYear: map['releaseYear'],
      description: map['description'],
      isPremium:
          rawPremium == true ||
          rawPremium == 1 ||
          rawPremium == '1' ||
          rawPremium == 'true',
      price: double.tryParse((map['price'] ?? 0).toString()) ?? 0,
      trackCount: map['trackCount'],
      order:
          int.tryParse((map['displayOrder'] ?? map['order'] ?? 0).toString()) ??
          0,
      trackOrder: _parseStringList(map['trackOrder']),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'title': title,
      'ownerType': ownerType,
      'ownerName': ownerName,
      'coverImage': coverImage,
      'releaseYear': releaseYear,
      'description': description,
      'isPremium': isPremium ? 1 : 0,
      'price': price,
      'trackCount': trackCount,
      'displayOrder': order,
      'trackOrder': jsonEncode(trackOrder),
    };
  }
}

List<String> _parseStringList(dynamic value) {
  if (value is List) {
    return value
        .map((item) => item.toString())
        .where((item) => item.isNotEmpty)
        .toList();
  }
  if (value is String && value.trim().isNotEmpty) {
    try {
      final decoded = jsonDecode(value);
      if (decoded is List) {
        return decoded
            .map((item) => item.toString())
            .where((item) => item.isNotEmpty)
            .toList();
      }
    } catch (_) {
      // Ignore malformed cache values.
    }
  }
  return const [];
}

class TrackEntity {
  final String id;
  final String albumId; // primary album (first of albumIds) — compat
  final List<String> albumIds; // all albums this song belongs to
  final String title;
  final String rawangTitle;
  final String artistName;
  final String composerName;
  final String albumName;
  final String ownerType;
  final int durationSeconds;
  final String audioUrl;
  final String lyrics;
  final String genre;
  final bool isDownloaded;
  final bool isFavorite;
  final int playCount;
  final bool hasKaraoke;
  final String? karaokeAudioUrl;
  final String createdAt;

  TrackEntity({
    required this.id,
    required this.albumId,
    List<String>? albumIds,
    required this.title,
    required this.rawangTitle,
    required this.artistName,
    this.composerName = '',
    required this.albumName,
    required this.ownerType,
    required this.durationSeconds,
    required this.audioUrl,
    required this.lyrics,
    required this.genre,
    this.isDownloaded = false,
    this.isFavorite = false,
    this.playCount = 0,
    this.hasKaraoke = false,
    this.karaokeAudioUrl,
    this.createdAt = '',
  }) : albumIds = albumIds ?? [albumId];

  TrackEntity copyWith({
    String? id,
    String? albumId,
    List<String>? albumIds,
    String? title,
    String? rawangTitle,
    String? artistName,
    String? composerName,
    String? albumName,
    String? ownerType,
    int? durationSeconds,
    String? audioUrl,
    String? lyrics,
    String? genre,
    bool? isDownloaded,
    bool? isFavorite,
    int? playCount,
    bool? hasKaraoke,
    String? karaokeAudioUrl,
    String? createdAt,
  }) {
    return TrackEntity(
      id: id ?? this.id,
      albumId: albumId ?? this.albumId,
      albumIds: albumIds ?? this.albumIds,
      title: title ?? this.title,
      rawangTitle: rawangTitle ?? this.rawangTitle,
      artistName: artistName ?? this.artistName,
      composerName: composerName ?? this.composerName,
      albumName: albumName ?? this.albumName,
      ownerType: ownerType ?? this.ownerType,
      durationSeconds: durationSeconds ?? this.durationSeconds,
      audioUrl: audioUrl ?? this.audioUrl,
      lyrics: lyrics ?? this.lyrics,
      genre: genre ?? this.genre,
      isDownloaded: isDownloaded ?? this.isDownloaded,
      isFavorite: isFavorite ?? this.isFavorite,
      playCount: playCount ?? this.playCount,
      hasKaraoke: hasKaraoke ?? this.hasKaraoke,
      karaokeAudioUrl: karaokeAudioUrl ?? this.karaokeAudioUrl,
      createdAt: createdAt ?? this.createdAt,
    );
  }

  factory TrackEntity.fromMap(Map<String, dynamic> map) {
    bool asBool(dynamic v) =>
        v == 1 || v == true || v == '1' || v == 'true' || v == 'True';
    int asInt(dynamic v) {
      if (v == null) return 0;
      if (v is int) return v;
      if (v is double) return v.toInt();
      return int.tryParse(v.toString()) ?? 0;
    }

    final rawKaraokeUrl = map['karaokeAudioUrl'];
    final karaokeUrl =
        rawKaraokeUrl == null || rawKaraokeUrl.toString() == 'null'
        ? null
        : rawKaraokeUrl.toString();

    // albumIds may arrive as a JSON list (API), a CSV string (SQLite join),
    // or be absent (legacy) — fall back to the single albumId.
    List<String> parsedAlbumIds = [];
    final rawAlbumIds = map['albumIds'];
    if (rawAlbumIds is List) {
      parsedAlbumIds = rawAlbumIds.map((e) => e.toString()).toList();
    } else if (rawAlbumIds is String && rawAlbumIds.isNotEmpty) {
      parsedAlbumIds = rawAlbumIds
          .split(',')
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty)
          .toList();
    }
    final primaryAlbumId = (map['albumId'] ?? '').toString();
    if (parsedAlbumIds.isEmpty && primaryAlbumId.isNotEmpty) {
      parsedAlbumIds = [primaryAlbumId];
    }

    return TrackEntity(
      id: (map['id'] ?? map['_id'] ?? '').toString(),
      albumId: parsedAlbumIds.isNotEmpty
          ? parsedAlbumIds.first
          : primaryAlbumId,
      albumIds: parsedAlbumIds,
      title: (map['title'] ?? '').toString(),
      rawangTitle: (map['rawangTitle'] ?? '').toString(),
      artistName: (map['artistName'] ?? '').toString(),
      composerName: (map['composerName'] ?? '').toString(),
      albumName: (map['albumName'] ?? '').toString(),
      ownerType: (map['ownerType'] ?? '').toString(),
      durationSeconds: asInt(map['durationSeconds']),
      audioUrl: (map['audioUrl'] ?? '').toString(),
      lyrics: (map['lyrics'] ?? '').toString(),
      genre: (map['genre'] ?? '').toString(),
      isDownloaded: asBool(map['isDownloaded']),
      isFavorite: asBool(map['isFavorite']),
      playCount: asInt(map['playCount']),
      hasKaraoke:
          asBool(map['hasKaraoke']) ||
          (karaokeUrl != null && karaokeUrl.trim().isNotEmpty),
      karaokeAudioUrl: karaokeUrl,
      createdAt: (map['createdAt'] ?? '').toString(),
    );
  }

  late final DateTime? _createdDate = _parseCreatedDate();

  DateTime? get createdDate => _createdDate;

  DateTime? _parseCreatedDate() {
    final parsed = DateTime.tryParse(createdAt);
    if (parsed != null) return parsed;
    if (id.length >= 8) {
      final seconds = int.tryParse(id.substring(0, 8), radix: 16);
      if (seconds != null && seconds > 1000000000) {
        return DateTime.fromMillisecondsSinceEpoch(seconds * 1000, isUtc: true);
      }
    }
    return null;
  }

  int get createdAtMillis => createdDate?.millisecondsSinceEpoch ?? 0;

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'albumId': albumId,
      'albumIds': albumIds,
      'title': title,
      'rawangTitle': rawangTitle,
      'artistName': artistName,
      'composerName': composerName,
      'albumName': albumName,
      'ownerType': ownerType,
      'durationSeconds': durationSeconds,
      'audioUrl': audioUrl,
      'lyrics': lyrics,
      'genre': genre,
      'isDownloaded': isDownloaded ? 1 : 0,
      'isFavorite': isFavorite ? 1 : 0,
      'playCount': playCount,
      'hasKaraoke': hasKaraoke ? 1 : 0,
      'karaokeAudioUrl': karaokeAudioUrl,
    };
  }
}

class HeroSlideEntity {
  final String id;
  final String eyebrow;
  final String title;
  final String subtitle;
  final String imageUrl; // relative MinIO key, resolved at runtime
  final int durationSeconds;
  final int order;
  final bool isActive;
  final String updatedAt;

  HeroSlideEntity({
    required this.id,
    this.eyebrow = '',
    required this.title,
    this.subtitle = '',
    this.imageUrl = '',
    this.durationSeconds = 6,
    this.order = 0,
    this.isActive = true,
    this.updatedAt = '',
  });

  factory HeroSlideEntity.fromMap(Map<String, dynamic> map) {
    int asInt(dynamic v, int fallback) {
      if (v == null) return fallback;
      if (v is int) return v;
      if (v is double) return v.toInt();
      return int.tryParse(v.toString()) ?? fallback;
    }

    bool asBool(dynamic v) =>
        v == 1 || v == true || v == '1' || v == 'true' || v == 'True';

    return HeroSlideEntity(
      id: (map['id'] ?? map['_id'] ?? '').toString(),
      eyebrow: (map['eyebrow'] ?? '').toString(),
      title: (map['title'] ?? '').toString(),
      subtitle: (map['subtitle'] ?? '').toString(),
      imageUrl: (map['imageUrl'] ?? '').toString(),
      durationSeconds: asInt(map['durationSeconds'], 6).clamp(3, 60),
      order: asInt(map['order'], 0),
      isActive: map.containsKey('isActive') ? asBool(map['isActive']) : true,
      updatedAt: (map['updatedAt'] ?? '').toString(),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'eyebrow': eyebrow,
      'title': title,
      'subtitle': subtitle,
      'imageUrl': imageUrl,
      'durationSeconds': durationSeconds,
      'order': order,
      'isActive': isActive ? 1 : 0,
      'updatedAt': updatedAt,
    };
  }
}

class ChatMessageEntity {
  final String id;
  final String senderName;
  final String message;
  final int timestamp;
  final bool isUser;

  ChatMessageEntity({
    required this.id,
    required this.senderName,
    required this.message,
    int? timestamp,
    this.isUser = false,
  }) : timestamp = timestamp ?? DateTime.now().millisecondsSinceEpoch;

  factory ChatMessageEntity.fromMap(Map<String, dynamic> map) {
    return ChatMessageEntity(
      id: map['id'],
      senderName: map['senderName'],
      message: map['message'],
      timestamp: map['timestamp'],
      isUser:
          map['isUser'] == true ||
          map['isUser'] == 1 ||
          map['isUser'] == '1' ||
          map['isUser'] == 'true',
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'senderName': senderName,
      'message': message,
      'timestamp': timestamp,
      'isUser': isUser ? 1 : 0,
    };
  }
}

class UserEntity {
  final String id;
  final String phone;
  final String? email;
  final String name;
  final String avatarUrl;
  final UserRole role;
  final SubscriptionPlan subscriptionPlan;
  final SubscriptionStatus subscriptionStatus;
  final int subscriptionExpiresAt; // epoch ms
  final int subscriptionStartedAt; // epoch ms
  final List<String> purchasedAlbumIds;
  final int? lastPaymentAt;
  final double? lastPaymentAmount;
  final bool mustChangePassword;
  final bool isVerified;
  final int createdTimestamp;
  final int updatedTimestamp;

  UserEntity({
    required this.id,
    required this.phone,
    this.email,
    required this.name,
    this.avatarUrl = '',
    this.role = UserRole.user,
    this.subscriptionPlan = SubscriptionPlan.free,
    this.subscriptionStatus = SubscriptionStatus.active,
    required this.subscriptionExpiresAt,
    required this.subscriptionStartedAt,
    this.purchasedAlbumIds = const [],
    this.lastPaymentAt,
    this.lastPaymentAmount,
    this.mustChangePassword = false,
    this.isVerified = false,
    int? createdTimestamp,
    int? updatedTimestamp,
  }) : createdTimestamp =
           createdTimestamp ?? DateTime.now().millisecondsSinceEpoch,
       updatedTimestamp =
           updatedTimestamp ?? DateTime.now().millisecondsSinceEpoch;

  bool get isSubscriptionActive =>
      subscriptionStatus == SubscriptionStatus.active &&
      DateTime.now().millisecondsSinceEpoch < subscriptionExpiresAt;

  /// Days past expiry (0 while still active).
  int get daysOverdue {
    final diff = DateTime.now().millisecondsSinceEpoch - subscriptionExpiresAt;
    if (diff <= 0) return 0;
    return (diff / 86400000).ceil();
  }

  /// Grace window after time-expiry with full access + banner.
  /// Admin-suspended accounts (status != active, date still future) skip grace.
  static const graceDays = 7;
  bool get inGracePeriod {
    if (isSubscriptionActive) return false;
    if (DateTime.now().millisecondsSinceEpoch < subscriptionExpiresAt) {
      return false;
    }
    return daysOverdue <= graceDays;
  }

  bool get isFreeTier => subscriptionPlan == SubscriptionPlan.free;

  bool hasPurchasedAlbum(String albumId) => purchasedAlbumIds.contains(albumId);

  int get purchasedAlbumCount => purchasedAlbumIds.length;

  factory UserEntity.fromMap(Map<String, dynamic> map) {
    UserRole parseRole(String? v) {
      switch (v) {
        case 'artist':
          return UserRole.artist;
        case 'admin':
          return UserRole.admin;
        default:
          return UserRole.user;
      }
    }

    SubscriptionPlan parsePlan(String? v) {
      switch (v) {
        case 'one_month':
          return SubscriptionPlan.oneMonth;
        case 'three_months':
          return SubscriptionPlan.threeMonths;
        case 'one_year':
          return SubscriptionPlan.oneYear;
        default:
          return SubscriptionPlan.free;
      }
    }

    SubscriptionStatus parseStatus(String? v) {
      switch (v) {
        case 'expired':
          return SubscriptionStatus.expired;
        case 'pending':
          return SubscriptionStatus.pending;
        default:
          return SubscriptionStatus.active;
      }
    }

    List<String> parseIdList(dynamic v) {
      if (v is List) {
        return v
            .map((item) {
              if (item is Map) {
                return (item['id'] ?? item['_id'] ?? '').toString();
              }
              return item.toString();
            })
            .where((id) => id.isNotEmpty)
            .toList();
      }
      if (v is String && v.trim().isNotEmpty) {
        return v
            .split(',')
            .map((id) => id.trim())
            .where((id) => id.isNotEmpty)
            .toList();
      }
      return const [];
    }

    int parseTimestamp(dynamic v) {
      if (v == null) return DateTime.now().millisecondsSinceEpoch;
      if (v is int) return v;
      if (v is String) {
        final dt = DateTime.tryParse(v);
        if (dt != null) return dt.millisecondsSinceEpoch;
        return int.tryParse(v) ?? DateTime.now().millisecondsSinceEpoch;
      }
      return DateTime.now().millisecondsSinceEpoch;
    }

    return UserEntity(
      id: (map['id'] ?? map['_id'] ?? '').toString(),
      phone: (map['phone'] ?? '').toString(),
      email: map['email']?.toString(),
      name: (map['name'] ?? '').toString(),
      avatarUrl: (map['avatarUrl'] ?? '').toString(),
      role: parseRole(map['role']?.toString()),
      subscriptionPlan: parsePlan(map['subscriptionPlan']?.toString()),
      subscriptionStatus: parseStatus(map['subscriptionStatus']?.toString()),
      subscriptionExpiresAt: parseTimestamp(map['subscriptionExpiresAt']),
      subscriptionStartedAt: parseTimestamp(
        map['subscriptionStartedAt'] ?? map['createdAt'],
      ),
      purchasedAlbumIds: parseIdList(map['purchasedAlbumIds']),
      lastPaymentAt: map['lastPaymentAt'] != null
          ? parseTimestamp(map['lastPaymentAt'])
          : null,
      lastPaymentAmount: map['lastPaymentAmount'] != null
          ? double.tryParse(map['lastPaymentAmount'].toString())
          : null,
      mustChangePassword:
          map['mustChangePassword'] == 1 || map['mustChangePassword'] == true,
      isVerified: map['isVerified'] == 1 || map['isVerified'] == true,
      createdTimestamp: parseTimestamp(
        map['createdAt'] ?? map['createdTimestamp'],
      ),
      updatedTimestamp: parseTimestamp(
        map['updatedAt'] ?? map['updatedTimestamp'],
      ),
    );
  }

  Map<String, dynamic> toMap() {
    String planToString(SubscriptionPlan p) {
      switch (p) {
        case SubscriptionPlan.oneMonth:
          return 'one_month';
        case SubscriptionPlan.threeMonths:
          return 'three_months';
        case SubscriptionPlan.oneYear:
          return 'one_year';
        default:
          return 'free';
      }
    }

    return {
      'id': id,
      'phone': phone,
      'email': email,
      'name': name,
      'avatarUrl': avatarUrl,
      'role': role.name,
      'subscriptionPlan': planToString(subscriptionPlan),
      'subscriptionStatus': subscriptionStatus.name,
      'subscriptionExpiresAt': subscriptionExpiresAt,
      'subscriptionStartedAt': subscriptionStartedAt,
      'purchasedAlbumIds': purchasedAlbumIds.join(','),
      'lastPaymentAt': lastPaymentAt,
      'lastPaymentAmount': lastPaymentAmount,
      'mustChangePassword': mustChangePassword ? 1 : 0,
      'isVerified': isVerified ? 1 : 0,
      'createdAt': createdTimestamp,
      'updatedAt': updatedTimestamp,
    };
  }

  UserEntity copyWith({
    String? phone,
    String? email,
    String? name,
    String? avatarUrl,
    UserRole? role,
    SubscriptionPlan? subscriptionPlan,
    SubscriptionStatus? subscriptionStatus,
    int? subscriptionExpiresAt,
    int? subscriptionStartedAt,
    List<String>? purchasedAlbumIds,
    bool? mustChangePassword,
    bool? isVerified,
  }) {
    return UserEntity(
      id: id,
      phone: phone ?? this.phone,
      email: email ?? this.email,
      name: name ?? this.name,
      avatarUrl: avatarUrl ?? this.avatarUrl,
      role: role ?? this.role,
      subscriptionPlan: subscriptionPlan ?? this.subscriptionPlan,
      subscriptionStatus: subscriptionStatus ?? this.subscriptionStatus,
      subscriptionExpiresAt:
          subscriptionExpiresAt ?? this.subscriptionExpiresAt,
      subscriptionStartedAt:
          subscriptionStartedAt ?? this.subscriptionStartedAt,
      purchasedAlbumIds: purchasedAlbumIds ?? this.purchasedAlbumIds,
      lastPaymentAt: lastPaymentAt,
      lastPaymentAmount: lastPaymentAmount,
      mustChangePassword: mustChangePassword ?? this.mustChangePassword,
      isVerified: isVerified ?? this.isVerified,
      createdTimestamp: createdTimestamp,
      updatedTimestamp: DateTime.now().millisecondsSinceEpoch,
    );
  }
}

class AlbumPurchaseEntity {
  final String id;
  final String albumId;
  final String albumTitle;
  final double amount;
  final String screenshotUrl;
  final String status;
  final String reviewNote;
  final DateTime? reviewedAt;
  final DateTime createdAt;

  AlbumPurchaseEntity({
    required this.id,
    required this.albumId,
    required this.albumTitle,
    required this.amount,
    required this.screenshotUrl,
    required this.status,
    this.reviewNote = '',
    this.reviewedAt,
    required this.createdAt,
  });

  bool get isPending => status == 'pending';
  bool get isApproved => status == 'approved';
  bool get isRejected => status == 'rejected';

  factory AlbumPurchaseEntity.fromMap(Map<String, dynamic> map) {
    DateTime? parseDate(dynamic value) {
      if (value == null) return null;
      return DateTime.tryParse(value.toString())?.toLocal();
    }

    return AlbumPurchaseEntity(
      id: (map['id'] ?? map['_id'] ?? '').toString(),
      albumId: (map['albumId'] ?? '').toString(),
      albumTitle: (map['albumTitle'] ?? '').toString(),
      amount: double.tryParse((map['amount'] ?? 0).toString()) ?? 0,
      screenshotUrl: (map['screenshotUrl'] ?? '').toString(),
      status: (map['status'] ?? 'pending').toString(),
      reviewNote: (map['reviewNote'] ?? '').toString(),
      reviewedAt: parseDate(map['reviewedAt']),
      createdAt: parseDate(map['createdAt']) ?? DateTime.now(),
    );
  }
}

class VideoEntity {
  final String id;
  final String title;
  final String description;
  final String category;
  final String youtubeVideoId;
  final int durationSeconds;
  final int order;
  final bool isPublished;

  VideoEntity({
    required this.id,
    required this.title,
    this.description = '',
    this.category = 'Other',
    required this.youtubeVideoId,
    this.durationSeconds = 0,
    this.order = 0,
    this.isPublished = true,
  });

  /// Free CDN thumbnail — no storage or bandwidth on our servers.
  String get thumbnailUrl => youtubeVideoId.isEmpty
      ? ''
      : 'https://i.ytimg.com/vi/$youtubeVideoId/hqdefault.jpg';

  String get watchUrl => 'https://www.youtube.com/watch?v=$youtubeVideoId';

  String get formattedDuration {
    if (durationSeconds <= 0) return '';
    final m = durationSeconds ~/ 60;
    final s = (durationSeconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  factory VideoEntity.fromMap(Map<String, dynamic> map) {
    int asInt(dynamic v, int fallback) {
      if (v == null) return fallback;
      if (v is int) return v;
      if (v is double) return v.toInt();
      return int.tryParse(v.toString()) ?? fallback;
    }

    bool asBool(dynamic v) =>
        v == 1 || v == true || v == '1' || v == 'true' || v == 'True';

    return VideoEntity(
      id: (map['id'] ?? map['_id'] ?? '').toString(),
      title: (map['title'] ?? '').toString(),
      description: (map['description'] ?? '').toString(),
      category: (map['category'] ?? 'Other').toString().trim().isEmpty
          ? 'Other'
          : (map['category']).toString().trim(),
      youtubeVideoId: (map['youtubeVideoId'] ?? '').toString(),
      durationSeconds: asInt(map['durationSeconds'], 0),
      order: asInt(map['order'], 0),
      isPublished: map.containsKey('isPublished')
          ? asBool(map['isPublished'])
          : true,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'title': title,
      'description': description,
      'category': category,
      'youtubeVideoId': youtubeVideoId,
      'durationSeconds': durationSeconds,
      'order': order,
      'isPublished': isPublished ? 1 : 0,
    };
  }
}
