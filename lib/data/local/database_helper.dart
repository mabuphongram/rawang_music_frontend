import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart';
import 'package:path_provider/path_provider.dart';
import 'package:rawang_melodies/data/local/entity/entities.dart';
import 'package:rawang_melodies/data/remote/api_service.dart';

class DatabaseHelper {
  static const _databaseName = "rawang_database.db";
  static const _databaseVersion = 17;

  DatabaseHelper._privateConstructor();
  static final DatabaseHelper instance = DatabaseHelper._privateConstructor();

  static Database? _database;

  Future<Database> get database async {
    if (_database != null) return _database!;
    _database = await _initDatabase();
    return _database!;
  }

  _initDatabase() async {
    final documentsDirectory = await getApplicationDocumentsDirectory();
    final path = join(documentsDirectory.path, _databaseName);
    return await openDatabase(
      path,
      version: _databaseVersion,
      onCreate: _onCreate,
      onUpgrade: _onUpgrade,
    );
  }

  Future _onUpgrade(Database db, int oldVersion, int newVersion) async {
    if (oldVersion < 3) {
      // For versions older than 3 (which required a schema change from coverResName to coverImage),
      // we do a full reset.
      await db.execute("DROP TABLE IF EXISTS albums");
      await db.execute("DROP TABLE IF EXISTS tracks");
      await db.execute("DROP TABLE IF EXISTS chat_messages");
      await db.execute("DROP TABLE IF EXISTS owners");
      await _onCreate(db, newVersion);
      return;
    }

    if (oldVersion == 3) {
      // Incremental migration for v3 -> v4: just add the owners table
      // This preserves all existing tracks, favorites, and downloaded status.
      await db.execute('''
        CREATE TABLE IF NOT EXISTS owners (
          id TEXT PRIMARY KEY,
          name TEXT,
          avatarUrl TEXT,
          description TEXT,
          ownerType TEXT
        )
      ''');
    }

    if (oldVersion < 5) {
      // v4 -> v5: add phone / socialLinks / stats columns for Image 1 design
      // Use ALTER TABLE with safe IF NOT EXISTS via try-catch for downgrade robustness.
      final cols = await db.rawQuery("PRAGMA table_info(owners)");
      final existing = cols.map((c) => c['name'] as String).toSet();
      if (!existing.contains('phone')) {
        await db.execute('ALTER TABLE owners ADD COLUMN phone TEXT DEFAULT ""');
      }
      if (!existing.contains('youtube')) {
        await db.execute(
          'ALTER TABLE owners ADD COLUMN youtube TEXT DEFAULT ""',
        );
      }
      if (!existing.contains('facebook')) {
        await db.execute(
          'ALTER TABLE owners ADD COLUMN facebook TEXT DEFAULT ""',
        );
      }
      if (!existing.contains('tiktok')) {
        await db.execute(
          'ALTER TABLE owners ADD COLUMN tiktok TEXT DEFAULT ""',
        );
      }
      if (!existing.contains('albumCount')) {
        await db.execute(
          'ALTER TABLE owners ADD COLUMN albumCount INTEGER DEFAULT 0',
        );
      }
      if (!existing.contains('trackCount')) {
        await db.execute(
          'ALTER TABLE owners ADD COLUMN trackCount INTEGER DEFAULT 0',
        );
      }
    }

    if (oldVersion < 6) {
      // v5 -> v6: add users table for Phone+Password JWT auth + manual subscription
      await db.execute('''
        CREATE TABLE IF NOT EXISTS users (
          id TEXT PRIMARY KEY,
          phone TEXT UNIQUE,
          email TEXT,
          name TEXT,
          avatarUrl TEXT DEFAULT "",
          role TEXT DEFAULT "user",
          subscriptionPlan TEXT DEFAULT "free",
          subscriptionStatus TEXT DEFAULT "active",
          subscriptionExpiresAt INTEGER,
          subscriptionStartedAt INTEGER,
          lastPaymentAt INTEGER,
          lastPaymentAmount REAL,
          mustChangePassword INTEGER DEFAULT 0,
          isVerified INTEGER DEFAULT 0,
          createdAt INTEGER,
          updatedAt INTEGER
        )
      ''');
    }

    if (oldVersion < 7) {
      // v6 -> v7: add hero_slides table for home 16:9 carousel
      await db.execute('''
        CREATE TABLE IF NOT EXISTS hero_slides (
          id TEXT PRIMARY KEY,
          eyebrow TEXT DEFAULT "",
          title TEXT,
          subtitle TEXT DEFAULT "",
          imageUrl TEXT DEFAULT "",
          durationSeconds INTEGER DEFAULT 6,
          slideOrder INTEGER DEFAULT 0,
          isActive INTEGER DEFAULT 1
        )
      ''');
    }

    if (oldVersion < 8) {
      // v7 -> v8: many-to-many track<->album membership (a song in multiple albums)
      await db.execute('''
        CREATE TABLE IF NOT EXISTS track_albums (
          trackId TEXT,
          albumId TEXT,
          PRIMARY KEY (trackId, albumId)
        )
      ''');
      // Backfill memberships from the legacy single albumId column
      await db.execute('''
        INSERT OR IGNORE INTO track_albums (trackId, albumId)
        SELECT id, albumId FROM tracks
        WHERE albumId IS NOT NULL AND albumId != ''
      ''');
    }

    if (oldVersion < 9) {
      // v8 -> v9: add composerName column for full player display
      final cols = await db.rawQuery("PRAGMA table_info(tracks)");
      final existing = cols.map((c) => c['name'] as String).toSet();
      if (!existing.contains('composerName')) {
        await db.execute(
          'ALTER TABLE tracks ADD COLUMN composerName TEXT DEFAULT ""',
        );
      }
    }

    if (oldVersion < 10) {
      // v9 -> v10: add videos table for home YouTube MTV row
      await db.execute('''
        CREATE TABLE IF NOT EXISTS videos (
          id TEXT PRIMARY KEY,
          title TEXT,
          description TEXT DEFAULT "",
          youtubeVideoId TEXT,
          durationSeconds INTEGER DEFAULT 0,
          videoOrder INTEGER DEFAULT 0,
          isPublished INTEGER DEFAULT 1
        )
      ''');
    }

    if (oldVersion < 11) {
      // v10 -> v11: add category for the Videos tab filters
      final cols = await db.rawQuery("PRAGMA table_info(videos)");
      final existing = cols.map((c) => c['name'] as String).toSet();
      if (!existing.contains('category')) {
        await db.execute(
          "ALTER TABLE videos ADD COLUMN category TEXT DEFAULT 'Other'",
        );
      }
    }

    if (oldVersion < 12) {
      final cols = await db.rawQuery("PRAGMA table_info(albums)");
      final existing = cols.map((c) => c['name'] as String).toSet();
      if (!existing.contains('isPremium')) {
        await db.execute(
          'ALTER TABLE albums ADD COLUMN isPremium INTEGER DEFAULT 0',
        );
      }
    }

    if (oldVersion < 13) {
      // v12 -> v13: remove the retired saved-playlist feature.
      await db.execute("DROP TABLE IF EXISTS playlist_tracks");
      await db.execute("DROP TABLE IF EXISTS playlists");
    }

    if (oldVersion < 14) {
      // v13 -> v14: one-time album pricing and permanent entitlements.
      final albumCols = await db.rawQuery("PRAGMA table_info(albums)");
      final albumExisting = albumCols.map((c) => c['name'] as String).toSet();
      if (!albumExisting.contains('price')) {
        await db.execute('ALTER TABLE albums ADD COLUMN price REAL DEFAULT 0');
      }
      final userCols = await db.rawQuery("PRAGMA table_info(users)");
      final userExisting = userCols.map((c) => c['name'] as String).toSet();
      if (!userExisting.contains('purchasedAlbumIds')) {
        await db.execute(
          'ALTER TABLE users ADD COLUMN purchasedAlbumIds TEXT DEFAULT ""',
        );
      }
    }

    if (oldVersion < 15) {
      // v14 -> v15: cache-bust hero slide images when slides are updated.
      final slideCols = await db.rawQuery("PRAGMA table_info(hero_slides)");
      final slideExisting = slideCols.map((c) => c['name'] as String).toSet();
      if (!slideExisting.contains('updatedAt')) {
        await db.execute(
          'ALTER TABLE hero_slides ADD COLUMN updatedAt TEXT DEFAULT ""',
        );
      }
    }

    if (oldVersion < 16) {
      // v15 -> v16: admin-controlled album display order.
      final albumCols = await db.rawQuery("PRAGMA table_info(albums)");
      final albumExisting = albumCols.map((c) => c['name'] as String).toSet();
      if (!albumExisting.contains('displayOrder')) {
        await db.execute(
          'ALTER TABLE albums ADD COLUMN displayOrder INTEGER DEFAULT 0',
        );
      }
    }

    if (oldVersion < 17) {
      // v16 -> v17: cache the per-album manual track order.
      final albumCols = await db.rawQuery("PRAGMA table_info(albums)");
      final albumExisting = albumCols.map((c) => c['name'] as String).toSet();
      if (!albumExisting.contains('trackOrder')) {
        await db.execute(
          "ALTER TABLE albums ADD COLUMN trackOrder TEXT DEFAULT '[]'",
        );
      }
    }
  }

  Future _onCreate(Database db, int version) async {
    await db.execute('''
      CREATE TABLE albums (
        id TEXT PRIMARY KEY,
        title TEXT,
        ownerType TEXT,
        ownerName TEXT,
        coverImage TEXT,
        releaseYear INTEGER,
        description TEXT,
        isPremium INTEGER DEFAULT 0,
        price REAL DEFAULT 0,
        trackCount INTEGER,
        displayOrder INTEGER DEFAULT 0,
        trackOrder TEXT DEFAULT '[]'
      )
    ''');

    await db.execute('''
      CREATE TABLE tracks (
        id TEXT PRIMARY KEY,
        albumId TEXT,
        title TEXT,
        rawangTitle TEXT,
        artistName TEXT,
        composerName TEXT DEFAULT "",
        albumName TEXT,
        ownerType TEXT,
        durationSeconds INTEGER,
        audioUrl TEXT,
        lyrics TEXT,
        genre TEXT,
        isDownloaded INTEGER,
        isFavorite INTEGER,
        playCount INTEGER,
        hasKaraoke INTEGER,
        karaokeAudioUrl TEXT
      )
    ''');

    await db.execute('''
      CREATE TABLE chat_messages (
        id TEXT PRIMARY KEY,
        senderName TEXT,
        message TEXT,
        timestamp INTEGER,
        attachedTrackId TEXT,
        attachedTrackTitle TEXT,
        isUser INTEGER
      )
    ''');

    await db.execute('''
      CREATE TABLE owners (
        id TEXT PRIMARY KEY,
        name TEXT,
        avatarUrl TEXT,
        description TEXT,
        ownerType TEXT,
        phone TEXT DEFAULT "",
        youtube TEXT DEFAULT "",
        facebook TEXT DEFAULT "",
        tiktok TEXT DEFAULT "",
        albumCount INTEGER DEFAULT 0,
        trackCount INTEGER DEFAULT 0
      )
    ''');

    await db.execute('''
      CREATE TABLE users (
        id TEXT PRIMARY KEY,
        phone TEXT UNIQUE,
        email TEXT,
        name TEXT,
        avatarUrl TEXT DEFAULT "",
        role TEXT DEFAULT "user",
        subscriptionPlan TEXT DEFAULT "free",
        subscriptionStatus TEXT DEFAULT "active",
        subscriptionExpiresAt INTEGER,
        subscriptionStartedAt INTEGER,
        purchasedAlbumIds TEXT DEFAULT "",
        lastPaymentAt INTEGER,
        lastPaymentAmount REAL,
        mustChangePassword INTEGER DEFAULT 0,
        isVerified INTEGER DEFAULT 0,
        createdAt INTEGER,
        updatedAt INTEGER
      )
    ''');

    await db.execute('''
      CREATE TABLE hero_slides (
        id TEXT PRIMARY KEY,
        eyebrow TEXT DEFAULT "",
        title TEXT,
        subtitle TEXT DEFAULT "",
        imageUrl TEXT DEFAULT "",
        durationSeconds INTEGER DEFAULT 6,
        slideOrder INTEGER DEFAULT 0,
        isActive INTEGER DEFAULT 1,
        updatedAt TEXT DEFAULT ""
      )
    ''');

    await db.execute('''
      CREATE TABLE track_albums (
        trackId TEXT,
        albumId TEXT,
        PRIMARY KEY (trackId, albumId)
      )
    ''');

    await db.execute('''
      CREATE TABLE videos (
        id TEXT PRIMARY KEY,
        title TEXT,
        description TEXT DEFAULT "",
        category TEXT DEFAULT 'Other',
        youtubeVideoId TEXT,
        durationSeconds INTEGER DEFAULT 0,
        videoOrder INTEGER DEFAULT 0,
        isPublished INTEGER DEFAULT 1
      )
    ''');

    // Initial empty state, will sync from API
    // batch.commit(noResult: true);
  }

  Future<void>? _syncFuture;

  Future<void> syncFromApi() {
    if (_syncFuture != null) return _syncFuture!;
    _syncFuture = _performSync().whenComplete(() => _syncFuture = null);
    return _syncFuture!;
  }

  Future<void> _performSync() async {
    final results = await Future.wait<Object?>([
      ApiService.fetchAlbumsOrNull(),
      ApiService.fetchTracks(),
      ApiService.fetchChatMessages(),
      ApiService.fetchOwners(),
      ApiService.fetchHeroSlidesOrNull(),
      ApiService.fetchVideos(),
    ]);

    final apiAlbums = results[0] as List<AlbumEntity>?;
    final apiTracks = results[1] as List<TrackEntity>;
    final apiMessages = results[2] as List<ChatMessageEntity>;
    final apiOwners = results[3] as List<OwnerEntity>;
    final apiHeroSlides = results[4] as List<HeroSlideEntity>?;
    final apiVideos = results[5] as List<VideoEntity>;

    final db = await database;

    await db.transaction((txn) async {
      Batch batch = txn.batch();

      if (apiAlbums != null) {
        for (var album in apiAlbums) {
          batch.insert(
            'albums',
            album.toMap(),
            conflictAlgorithm: ConflictAlgorithm.replace,
          );
        }
        // Drop cached albums that are no longer published (or were deleted).
        // A failed fetch returns null and leaves the cache untouched.
        final publishedAlbumIds = apiAlbums.map((album) => album.id).toSet();
        final cachedAlbumRows = await txn.query('albums', columns: ['id']);
        for (final row in cachedAlbumRows) {
          final cachedId = (row['id'] ?? '').toString();
          if (cachedId.isNotEmpty && !publishedAlbumIds.contains(cachedId)) {
            batch.delete('albums', where: 'id = ?', whereArgs: [cachedId]);
          }
        }
      }
      for (var owner in apiOwners) {
        batch.insert('owners', {
          'id': owner.id,
          'name': owner.name,
          'avatarUrl': owner.avatarUrl,
          'description': owner.description,
          'ownerType': owner.ownerType,
          'phone': owner.phone,
          'youtube': owner.socialLinks.youtube,
          'facebook': owner.socialLinks.facebook,
          'tiktok': owner.socialLinks.tiktok,
          'albumCount': owner.albumCount,
          'trackCount': owner.trackCount,
        }, conflictAlgorithm: ConflictAlgorithm.replace);
      }
      for (var msg in apiMessages) {
        batch.insert(
          'chat_messages',
          msg.toMap(),
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
      if (apiHeroSlides != null) {
        for (var slide in apiHeroSlides) {
          final m = slide.toMap();
          batch.insert('hero_slides', {
            'id': m['id'],
            'eyebrow': m['eyebrow'],
            'title': m['title'],
            'subtitle': m['subtitle'],
            'imageUrl': m['imageUrl'],
            'durationSeconds': m['durationSeconds'],
            'slideOrder': m['order'],
            'isActive': m['isActive'],
            'updatedAt': m['updatedAt'],
          }, conflictAlgorithm: ConflictAlgorithm.replace);
        }
        // Remove cached slides that were deleted, hidden, or deactivated.
        final activeSlideIds = apiHeroSlides.map((slide) => slide.id).toSet();
        final cachedSlideRows = await txn.query('hero_slides', columns: ['id']);
        for (final row in cachedSlideRows) {
          final cachedId = (row['id'] ?? '').toString();
          if (cachedId.isNotEmpty && !activeSlideIds.contains(cachedId)) {
            batch.delete('hero_slides', where: 'id = ?', whereArgs: [cachedId]);
          }
        }
      }
      for (var video in apiVideos) {
        final m = video.toMap();
        batch.insert('videos', {
          'id': m['id'],
          'title': m['title'],
          'description': m['description'],
          'category': m['category'],
          'youtubeVideoId': m['youtubeVideoId'],
          'durationSeconds': m['durationSeconds'],
          'videoOrder': m['order'],
          'isPublished': m['isPublished'],
        }, conflictAlgorithm: ConflictAlgorithm.replace);
      }

      // Merge tracks carefully to preserve user's downloaded/favorite state
      final existingMaps = await txn.query('tracks');
      final existingTracks = existingMaps
          .map((e) => TrackEntity.fromMap(e))
          .toList();
      final Map<String, TrackEntity> existingTrackMap = {
        for (var t in existingTracks) t.id: t,
      };

      for (var track in apiTracks) {
        var newTrack = track;
        if (existingTrackMap.containsKey(track.id)) {
          final existing = existingTrackMap[track.id]!;
          newTrack = newTrack.copyWith(
            isDownloaded: existing.isDownloaded,
            isFavorite: existing.isFavorite,
          );
        }
        final row = Map<String, dynamic>.from(newTrack.toMap())
          ..remove('albumIds');
        batch.insert(
          'tracks',
          row,
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
        // Refresh many-to-many album memberships for this track
        await txn.delete(
          'track_albums',
          where: 'trackId = ?',
          whereArgs: [newTrack.id],
        );
        for (final aid in newTrack.albumIds) {
          batch.insert('track_albums', {
            'trackId': newTrack.id,
            'albumId': aid,
          }, conflictAlgorithm: ConflictAlgorithm.replace);
        }
      }

      await batch.commit(noResult: true);
    });
  }

  // DAO equivalents
  /// Attach many-to-many album memberships to tracks in a single query.
  Future<List<TrackEntity>> _withAlbumIds(
    Database db,
    List<TrackEntity> tracks,
  ) async {
    if (tracks.isEmpty) return tracks;
    final rows = await db.query('track_albums');
    final Map<String, List<String>> byTrack = {};
    for (final r in rows) {
      final tid = (r['trackId'] ?? '').toString();
      final aid = (r['albumId'] ?? '').toString();
      if (tid.isEmpty || aid.isEmpty) continue;
      byTrack.putIfAbsent(tid, () => []).add(aid);
    }
    return tracks.map((t) {
      final ids = byTrack[t.id];
      if (ids == null || ids.isEmpty) return t;
      return t.copyWith(albumId: ids.first, albumIds: ids);
    }).toList();
  }

  Map<String, dynamic> _trackRow(TrackEntity track) {
    final row = Map<String, dynamic>.from(track.toMap());
    row.remove(
      'albumIds',
    ); // junction table carries the list; SQLite has no arrays
    return row;
  }

  Future<void> _writeTrackAlbums(
    Database db,
    String trackId,
    List<String> albumIds,
  ) async {
    await db.delete('track_albums', where: 'trackId = ?', whereArgs: [trackId]);
    final batch = db.batch();
    for (final aid in albumIds) {
      batch.insert('track_albums', {
        'trackId': trackId,
        'albumId': aid,
      }, conflictAlgorithm: ConflictAlgorithm.replace);
    }
    await batch.commit(noResult: true);
  }

  Future<List<AlbumEntity>> getAllAlbums() async {
    final db = await database;
    final maps = await db.query(
      'albums',
      orderBy: 'displayOrder ASC, title ASC',
    );
    return maps.map((e) => AlbumEntity.fromMap(e)).toList();
  }

  Future<List<HeroSlideEntity>> getAllHeroSlides() async {
    final db = await database;
    final maps = await db.query('hero_slides', orderBy: 'slideOrder ASC');
    return maps.map((e) {
      final m = Map<String, dynamic>.from(e);
      m['order'] = m['slideOrder'] ?? 0;
      m.remove('slideOrder');
      return HeroSlideEntity.fromMap(m);
    }).toList();
  }

  Future<List<VideoEntity>> getAllVideos() async {
    final db = await database;
    final maps = await db.query('videos', orderBy: 'videoOrder ASC');
    return maps.map((e) {
      final m = Map<String, dynamic>.from(e);
      m['order'] = m['videoOrder'] ?? 0;
      m.remove('videoOrder');
      return VideoEntity.fromMap(m);
    }).toList();
  }

  Future<List<OwnerEntity>> getAllOwners() async {
    final db = await database;
    final maps = await db.query('owners');
    return maps.map((e) {
      // Merge flat social columns into nested map for fromMap
      final m = Map<String, dynamic>.from(e);
      // Ensure socialLinks object exists for fromMap fallback
      if (m['youtube'] != null ||
          m['facebook'] != null ||
          m['tiktok'] != null) {
        m['socialLinks'] = {
          'youtube': m['youtube'] ?? '',
          'facebook': m['facebook'] ?? '',
          'tiktok': m['tiktok'] ?? '',
        };
      }
      return OwnerEntity.fromMap(m, ownerType: e['ownerType'] as String);
    }).toList();
  }

  Future<List<TrackEntity>> getAllTracks() async {
    final db = await database;
    final maps = await db.query('tracks');
    return _withAlbumIds(db, maps.map((e) => TrackEntity.fromMap(e)).toList());
  }

  Future<List<TrackEntity>> getTracksByAlbum(String albumId) async {
    final db = await database;
    final maps = await db.rawQuery(
      '''
      SELECT t.* FROM tracks t
      INNER JOIN track_albums ta ON t.id = ta.trackId
      WHERE ta.albumId = ?
    ''',
      [albumId],
    );
    return _withAlbumIds(db, maps.map((e) => TrackEntity.fromMap(e)).toList());
  }

  Future<List<TrackEntity>> getDownloadedTracks() async {
    final db = await database;
    final maps = await db.query('tracks', where: 'isDownloaded = 1');
    return _withAlbumIds(db, maps.map((e) => TrackEntity.fromMap(e)).toList());
  }

  Future<List<TrackEntity>> getFavoriteTracks() async {
    final db = await database;
    final maps = await db.query('tracks', where: 'isFavorite = 1');
    return _withAlbumIds(db, maps.map((e) => TrackEntity.fromMap(e)).toList());
  }

  Future<void> updateDownloadStatus(String trackId, bool isDownloaded) async {
    final db = await database;
    await db.update(
      'tracks',
      {'isDownloaded': isDownloaded ? 1 : 0},
      where: 'id = ?',
      whereArgs: [trackId],
    );
  }

  Future<void> updateFavoriteStatus(String trackId, bool isFavorite) async {
    final db = await database;
    await db.update(
      'tracks',
      {'isFavorite': isFavorite ? 1 : 0},
      where: 'id = ?',
      whereArgs: [trackId],
    );
  }

  Future<List<ChatMessageEntity>> getAllMessages() async {
    final db = await database;
    final maps = await db.query('chat_messages', orderBy: 'timestamp ASC');
    return maps.map((e) => ChatMessageEntity.fromMap(e)).toList();
  }

  Future<void> insertMessage(ChatMessageEntity message) async {
    final db = await database;
    await db.insert(
      'chat_messages',
      message.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> insertTrack(TrackEntity track) async {
    final db = await database;
    await db.insert(
      'tracks',
      _trackRow(track),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
    await _writeTrackAlbums(db, track.id, track.albumIds);
  }

  Future<void> insertAlbum(AlbumEntity album) async {
    final db = await database;
    await db.insert(
      'albums',
      album.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  // ── Users DAO (Phone+Password JWT + manual subscription) ───────────────
  Future<void> upsertUser(UserEntity user) async {
    final db = await database;
    await db.insert(
      'users',
      user.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<UserEntity?> getCurrentUser() async {
    final db = await database;
    final maps = await db.query('users', limit: 1, orderBy: 'updatedAt DESC');
    if (maps.isEmpty) return null;
    return UserEntity.fromMap(maps.first);
  }

  Future<UserEntity?> getUserByPhone(String phone) async {
    final db = await database;
    final maps = await db.query(
      'users',
      where: 'phone = ?',
      whereArgs: [phone],
    );
    if (maps.isEmpty) return null;
    return UserEntity.fromMap(maps.first);
  }

  Future<void> clearUsers() async {
    final db = await database;
    await db.delete('users');
  }

  Future<void> deleteUser(String id) async {
    final db = await database;
    await db.delete('users', where: 'id = ?', whereArgs: [id]);
  }
}
