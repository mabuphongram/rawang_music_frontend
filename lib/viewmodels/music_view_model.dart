import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:socket_io_client/socket_io_client.dart' as IO;
import 'package:rawang_melodies/data/remote/api_service.dart';
import 'package:rawang_melodies/data/remote/auth_service.dart';
import 'package:rawang_melodies/data/local/database_helper.dart';
import 'package:rawang_melodies/data/local/entity/entities.dart';
import 'package:rawang_melodies/player/audio_player_engine.dart';
import 'package:rawang_melodies/services/download_manager.dart';
import 'package:rawang_melodies/ui/app_feedback.dart';

enum AppTab { home, albums, videos, offline, chat }

class MusicViewModel extends ChangeNotifier {
  final DatabaseHelper db = DatabaseHelper.instance;
  final AudioPlayerEngine playerEngine;

  Future<void> _downloadQueue = Future.value();
  final Set<String> _queuedDownloadIds = {};

  AppTab currentTab = AppTab.home;
  String searchQuery = "";
  String selectedOwnerFilter = "ALL";
  String? selectedOwnerName; // when set, filter by exact owner name
  AlbumEntity? selectedAlbum;
  AlbumEntity? homeSelectedAlbum;

  // Sync State
  bool isSyncing = false;
  DateTime? lastSyncedAt;
  String? syncError;

  static const _refreshCooldown = Duration(seconds: 30);
  Future<void>? _refreshFuture;

  List<AlbumEntity> albums = [];
  List<TrackEntity> tracks = [];
  List<OwnerEntity> owners = [];
  List<TrackEntity> downloadedTracks = [];
  List<TrackEntity> favoriteTracks = [];
  List<HeroSlideEntity> heroSlides = [];
  List<VideoEntity> videos = [];

  // â”€â”€ Online presence â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€
  int onlineCount = 0;
  List<String> onlineNames = [];
  IO.Socket? _presenceSocket;
  String? _lastPresenceTrackId;
  bool? _lastPresencePlaying;
  String? _presenceUserId;
  Timer? _presenceDebounce;
  PlayerStateData? _lastPlayerSnapshot;

  List<AlbumEntity> get filteredAlbums {
    final query = searchQuery.trim().toLowerCase();
    return albums.where((album) {
      // If a specific owner name is set, filter by exact name only
      bool matchesOwner;
      if (selectedOwnerName != null && selectedOwnerName!.isNotEmpty) {
        matchesOwner = album.ownerName == selectedOwnerName;
      } else {
        matchesOwner =
            selectedOwnerFilter == "ALL" ||
            (selectedOwnerFilter == "SINGER" &&
                album.ownerType == OwnerType.singer.name) ||
            (selectedOwnerFilter == "ORGANIZATION" &&
                album.ownerType == OwnerType.organization.name) ||
            (selectedOwnerFilter == "ANONYMOUS" &&
                album.ownerType == OwnerType.anonymous.name) ||
            album.ownerType == selectedOwnerFilter;
      }

      final matchesSearch =
          query.isEmpty ||
          album.title.toLowerCase().contains(query) ||
          album.ownerName.toLowerCase().contains(query);

      return matchesOwner && matchesSearch;
    }).toList();
  }

  String? _artUriForTrack(TrackEntity track) {
    for (final album in albums) {
      if (track.albumIds.contains(album.id) && album.coverImage.isNotEmpty) {
        return ApiService.resolveMediaUrl(album.coverImage);
      }
    }
    return null;
  }

  List<TrackEntity> tracksForAlbum(AlbumEntity album) {
    final albumTracks = tracks
        .where((track) => track.albumIds.contains(album.id))
        .toList();
    if (album.trackOrder.isEmpty) return albumTracks;

    final orderIndex = {
      for (var i = 0; i < album.trackOrder.length; i++) album.trackOrder[i]: i,
    };
    final originalIndex = {
      for (var i = 0; i < albumTracks.length; i++) albumTracks[i].id: i,
    };
    albumTracks.sort((a, b) {
      final aOrder = orderIndex[a.id];
      final bOrder = orderIndex[b.id];
      if (aOrder != null && bOrder != null) return aOrder.compareTo(bOrder);
      if (aOrder != null) return -1;
      if (bOrder != null) return 1;
      return (originalIndex[a.id] ?? 0).compareTo(originalIndex[b.id] ?? 0);
    });
    return albumTracks;
  }

  List<TrackEntity> get currentAlbumTracks {
    if (selectedAlbum == null) return [];
    return tracksForAlbum(selectedAlbum!);
  }

  Set<String> _purchasedAlbumIds = {};

  void updatePurchasedAlbumIds(Iterable<String> albumIds) {
    _purchasedAlbumIds = albumIds.toSet();
  }

  bool isAlbumUnlocked(AlbumEntity album) =>
      !album.isPremium || _purchasedAlbumIds.contains(album.id);

  bool isAlbumPurchased(AlbumEntity album) =>
      album.isPremium && _purchasedAlbumIds.contains(album.id);

  bool isTrackPremium(TrackEntity track) {
    for (final album in albums) {
      if (album.isPremium && track.albumIds.contains(album.id)) return true;
    }
    return false;
  }

  bool isTrackLocked(TrackEntity track) {
    for (final album in albums) {
      if (album.isPremium &&
          track.albumIds.contains(album.id) &&
          !_purchasedAlbumIds.contains(album.id)) {
        return true;
      }
    }
    return false;
  }

  List<TrackEntity> get playableTracks =>
      tracks.where((track) => !isTrackLocked(track)).toList();

  late Future<void> initializationDone;

  MusicViewModel(this.playerEngine) {
    playerEngine.isTrackBlocked = isTrackLocked;
    playerEngine.artUriProvider = _artUriForTrack;
    playerEngine.onBlockedPremiumPlay = () {
      AppFeedback.showSnack('Buy this album to unlock all of its songs.');
    };
    playerEngine.onNetworkPlaybackError = AppFeedback.showOfflineSnack;
    initializationDone = _loadData();
    playerEngine.addListener(() {
      final state = playerEngine.playerState;
      final previous = _lastPlayerSnapshot;
      _lastPlayerSnapshot = state;
      final hasVisibleChange =
          previous == null ||
          previous.currentTrack?.id != state.currentTrack?.id ||
          previous.isPlaying != state.isPlaying ||
          previous.durationSec != state.durationSec ||
          previous.currentIndex != state.currentIndex ||
          previous.isLooping != state.isLooping ||
          previous.isShuffle != state.isShuffle ||
          previous.isKaraokeMode != state.isKaraokeMode ||
          previous.playlistQueue.length != state.playlistQueue.length;
      if (hasVisibleChange) notifyListeners();
      _syncPresenceFromPlayer();
    });
    // Increment play count only when a track finishes playing naturally
    playerEngine.onTrackCompleted = (track) {
      ApiService.incrementPlayCount(track.id);
    };
    _initPresenceSocket();
  }

  void _initPresenceSocket() {
    final socketUrl = ApiService.socketBaseUrl;
    _presenceSocket = IO.io(socketUrl, <String, dynamic>{
      'transports': ['websocket'],
      'autoConnect': true,
    });

    _presenceSocket?.onConnect((_) {
      print('Presence socket connected');
      _lastPresenceTrackId = null;
      _lastPresencePlaying = null;
      _sendPresence(register: true);
    });

    _presenceSocket?.on('online_count', (data) {
      final count = data is num
          ? data.toInt()
          : int.tryParse(data?.toString() ?? '') ?? 0;
      onlineCount = count;
      notifyListeners();
    });

    _presenceSocket?.on('online_names', (data) {
      final names = <String>[];
      if (data is List) {
        for (final item in data) {
          final name = item?.toString().trim() ?? '';
          if (name.isNotEmpty && !names.contains(name)) names.add(name);
        }
      }
      if (listEquals(onlineNames, names)) return;
      onlineNames = names;
      notifyListeners();
    });

    _presenceSocket?.onConnectError((error) {
      print('Presence socket error: $error');
    });

    _presenceSocket?.onDisconnect((_) {
      print('Presence socket disconnected');
    });
  }

  String get _presencePlatform {
    if (kIsWeb) return 'web';
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        return 'android';
      case TargetPlatform.iOS:
        return 'ios';
      case TargetPlatform.windows:
        return 'windows';
      case TargetPlatform.macOS:
        return 'macos';
      case TargetPlatform.linux:
        return 'linux';
      default:
        return 'unknown';
    }
  }

  /// Called from the main screen whenever the signed-in account changes so
  /// the admin live list reflects the correct name/role immediately.
  void updatePresenceIdentity(UserEntity? user) {
    final id = user?.id;
    if (id == _presenceUserId) return;
    _presenceUserId = id;
    _sendPresence(register: true);
  }

  void _syncPresenceFromPlayer() {
    final state = playerEngine.playerState;
    final trackId = state.currentTrack?.id;
    final playing = state.isPlaying;
    if (trackId == _lastPresenceTrackId && playing == _lastPresencePlaying) {
      return;
    }
    _lastPresenceTrackId = trackId;
    _lastPresencePlaying = playing;
    _presenceDebounce?.cancel();
    _presenceDebounce = Timer(
      const Duration(milliseconds: 900),
      () => _sendPresence(register: false),
    );
  }

  Future<void> _sendPresence({required bool register}) async {
    final socket = _presenceSocket;
    if (socket == null || !socket.connected) return;

    final user = await AuthService.getCachedUser();
    final state = playerEngine.playerState;
    final track = state.currentTrack;

    final payload = <String, dynamic>{
      'userId': user?.id,
      'name': user?.name ?? 'Guest listener',
      'email': user?.email ?? '',
      'avatarUrl': user?.avatarUrl ?? '',
      'role': user == null ? 'guest' : user.role.name,
      'platform': _presencePlatform,
      'app': kIsWeb ? 'web' : 'flutter',
      'appVersion': '1.0',
      'status': track != null ? 'listening' : 'browsing',
      'currentTrack': track == null
          ? null
          : <String, dynamic>{
              'id': track.id,
              'title': track.title,
              'artistName': track.artistName,
              'albumName': track.albumName,
            },
    };

    socket.emit(register ? 'presence:register' : 'presence:update', payload);
  }

  @override
  void dispose() {
    _presenceDebounce?.cancel();
    _presenceSocket?.disconnect();
    _presenceSocket?.dispose();
    super.dispose();
  }

  /// Retry sync after offline/retry from splash screen
  Future<void> retryInitialization() {
    initializationDone = _loadData(forceRefresh: true);
    return initializationDone;
  }

  /// Refreshes the server-backed catalog into SQLite and updates the UI.
  ///
  /// Concurrent calls share one request. Background refreshes are skipped when
  /// the last successful sync is still fresh; user-initiated refreshes pass
  /// [force] to bypass that guard.
  Future<void> refreshFromServer({bool force = false}) {
    final pending = _refreshFuture;
    if (pending != null) return pending;

    final lastSync = lastSyncedAt;
    if (!force &&
        lastSync != null &&
        DateTime.now().difference(lastSync) < _refreshCooldown) {
      return Future.value();
    }

    final future = _syncAndReload();
    _refreshFuture = future.whenComplete(() => _refreshFuture = null);
    return _refreshFuture!;
  }

  Future<void> _loadData({bool forceRefresh = false}) async {
    // â”€â”€ Step 1: show cached data instantly â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€
    albums = await db.getAllAlbums();
    tracks = await db.getAllTracks();
    owners = await db.getAllOwners();
    heroSlides = (await db.getAllHeroSlides()).where((s) => s.isActive).toList()
      ..sort((a, b) => a.order.compareTo(b.order));
    videos = await db.getAllVideos();
    downloadedTracks = await db.getDownloadedTracks();
    favoriteTracks = await db.getFavoriteTracks();
    await _reconcileDownloads();
    _pauseIfPremiumCurrent();
    notifyListeners(); // â† UI renders immediately with cached data

    // â”€â”€ Step 2: sync from API in background, write to cache, refresh UI â”€
    await refreshFromServer(force: forceRefresh);
  }

  Future<void> _syncAndReload() async {
    isSyncing = true;
    syncError = null;
    notifyListeners();

    try {
      await db.syncFromApi(); // fetch ï¿½+' store to SQLite (owners included)
      lastSyncedAt = DateTime.now();

      albums = await db.getAllAlbums(); // read fresh cache
      tracks = await db.getAllTracks();
      owners = await db.getAllOwners(); // read fresh owners from cache
      heroSlides =
          (await db.getAllHeroSlides()).where((s) => s.isActive).toList()
            ..sort((a, b) => a.order.compareTo(b.order));
      videos = (await db.getAllVideos()).where((v) => v.isPublished).toList()
        ..sort((a, b) => a.order.compareTo(b.order));
      downloadedTracks = await db.getDownloadedTracks();
      favoriteTracks = await db.getFavoriteTracks();
      await _reconcileDownloads();
      _pauseIfPremiumCurrent();
    } catch (e) {
      syncError = "Failed to sync: $e";
      debugPrint(syncError);
    } finally {
      isSyncing = false;
      notifyListeners(); // ï¿½+? UI refreshes silently with fresh data or error state
    }
  }

  void _pauseIfPremiumCurrent() {
    final current = playerEngine.playerState.currentTrack;
    if (current != null && isTrackLocked(current)) {
      playerEngine.pausePlayback();
    }
  }

  Future<void> _reconcileDownloads() async {
    await DownloadManager.instance.initialize();
    if (!DownloadManager.instance.isInitialized) return;
    final storedIds = DownloadManager.instance.downloadedTrackIds;

    final staleIds = <String>[];
    for (final track in downloadedTracks) {
      if (!storedIds.contains(track.id)) staleIds.add(track.id);
    }

    final missingFlags = <String>[];
    for (final track in tracks) {
      if (storedIds.contains(track.id) && !track.isDownloaded) {
        missingFlags.add(track.id);
      }
    }

    for (final trackId in staleIds) {
      await db.updateDownloadStatus(trackId, false);
    }
    for (final trackId in missingFlags) {
      await db.updateDownloadStatus(trackId, true);
    }

    await _refreshDownloadedState(notify: false);
  }

  Future<void> _refreshDownloadedState({bool notify = true}) async {
    final storedIds = DownloadManager.instance.downloadedTrackIds;

    TrackEntity withDownloadFlag(TrackEntity track) {
      final isDownloaded = storedIds.contains(track.id);
      return track.isDownloaded == isDownloaded
          ? track
          : track.copyWith(isDownloaded: isDownloaded);
    }

    tracks = tracks.map(withDownloadFlag).toList();
    favoriteTracks = favoriteTracks.map(withDownloadFlag).toList();
    downloadedTracks = (await db.getDownloadedTracks())
        .where((track) => storedIds.contains(track.id))
        .toList();

    final current = playerEngine.playerState.currentTrack;
    if (current != null &&
        current.isDownloaded != storedIds.contains(current.id)) {
      playerEngine.updateTrackMetadata(
        current.copyWith(isDownloaded: storedIds.contains(current.id)),
      );
    }

    if (notify) notifyListeners();
  }

  void selectTab(AppTab tab) {
    currentTab = tab;
    selectedAlbum = null;
    notifyListeners();
  }

  void updateSearchQuery(String query) {
    searchQuery = query;
    notifyListeners();
  }

  void setOwnerFilter(String filter) {
    selectedOwnerFilter = filter;
    selectedOwnerName = null; // clear name filter when using type filter
    notifyListeners();
  }

  void setOwnerNameFilter(String ownerName) {
    selectedOwnerName = ownerName;
    selectedOwnerFilter = "ALL"; // clear type filter when filtering by name
    notifyListeners();
  }

  void selectAlbum(AlbumEntity? album) {
    selectedAlbum = album;
    notifyListeners();
  }

  void selectHomeAlbum(AlbumEntity? album) {
    homeSelectedAlbum = album;
    notifyListeners();
  }

  void playTrack(TrackEntity track, {List<TrackEntity>? playlistContext}) {
    if (isTrackLocked(track)) {
      AppFeedback.showSnack(
        'This song is locked because it belongs to a premium album.',
      );
      return;
    }
    final queue = (playlistContext ?? [track])
        .where((item) => !isTrackLocked(item))
        .toList();
    if (!queue.any((item) => item.id == track.id)) {
      queue.insert(0, track);
    }
    playerEngine.playTrack(track, queue: queue);
  }

  Future<void> toggleDownload(TrackEntity track) {
    if (!track.isDownloaded && isTrackLocked(track)) {
      AppFeedback.showSnack('Premium album tracks cannot be downloaded.');
      return Future.value();
    }
    if (!_queuedDownloadIds.add(track.id)) {
      AppFeedback.showSnack('Download already in progress.');
      return Future.value();
    }

    final completer = Completer<void>();
    _downloadQueue = _downloadQueue.then((_) async {
      try {
        await _applyDownloadToggle(track);
      } catch (e) {
        debugPrint('Download toggle failed for ${track.id}: $e');
        AppFeedback.showSnack('Download failed. Please try again.');
      } finally {
        _queuedDownloadIds.remove(track.id);
        completer.complete();
      }
    });
    return completer.future;
  }

  Future<void> _applyDownloadToggle(TrackEntity track) async {
    final manager = DownloadManager.instance;
    await manager.initialize();

    if (manager.hasDownloaded(track.id)) {
      await manager.remove(track.id);
      await db.updateDownloadStatus(track.id, false);
      await _refreshDownloadedState();
      AppFeedback.showSnack('Removed "${track.title}" from downloads.');
      return;
    }

    if (manager.downloadedCount >= DownloadManager.maxDownloadedSongs) {
      AppFeedback.showDownloadLimitDialog(
        limit: DownloadManager.maxDownloadedSongs,
      );
      return;
    }

    final remoteUrl = ApiService.resolveMediaUrl(track.audioUrl);
    if (!remoteUrl.startsWith('http://') && !remoteUrl.startsWith('https://')) {
      AppFeedback.showSnack('This track cannot be downloaded.');
      return;
    }

    final karaokeRawUrl = track.karaokeAudioUrl?.trim() ?? '';
    String? karaokeRemoteUrl;
    if (karaokeRawUrl.isNotEmpty) {
      karaokeRemoteUrl = ApiService.resolveMediaUrl(karaokeRawUrl);
      if (!karaokeRemoteUrl.startsWith('http://') &&
          !karaokeRemoteUrl.startsWith('https://')) {
        AppFeedback.showSnack('This track cannot be downloaded.');
        return;
      }
    }

    var downloadKaraoke = false;
    if (karaokeRemoteUrl != null) {
      final choice = await AppFeedback.showKaraokeDownloadDialog(
        trackTitle: track.title,
      );
      if (choice == null) return;
      downloadKaraoke = choice;
    }

    AppFeedback.showSnack(
      downloadKaraoke
          ? 'Downloading "${track.title}" and karaoke...'
          : 'Downloading "${track.title}"...',
    );
    final downloaded = await manager.download(
      trackId: track.id,
      remoteUrl: remoteUrl,
      karaokeRemoteUrl: downloadKaraoke ? karaokeRemoteUrl : null,
    );
    if (!downloaded) {
      AppFeedback.showSnack('Download failed. Check your connection.');
      return;
    }

    await db.updateDownloadStatus(track.id, true);
    await _refreshDownloadedState();
    AppFeedback.showSnack(
      downloadKaraoke
          ? '"${track.title}" and its karaoke are available offline.'
          : '"${track.title}" is available offline.',
    );
  }

  Future<void> toggleFavorite(TrackEntity track) async {
    await db.updateFavoriteStatus(track.id, !track.isFavorite);
    await _loadData();
  }

  void toggleKaraokeMode() {
    playerEngine.toggleKaraokeMode();
  }
}
