import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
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
  // Legacy playlist state - retained for DB but UI discarded
  PlaylistEntity? selectedPlaylist;
  bool isCreatePlaylistDialogOpen = false;
  TrackEntity? trackToAddToPlaylist;

  // Sync State
  bool isSyncing = false;
  DateTime? lastSyncedAt;
  String? syncError;

  List<AlbumEntity> albums = [];
  List<TrackEntity> tracks = [];
  List<OwnerEntity> owners = [];
  List<TrackEntity> downloadedTracks = [];
  List<TrackEntity> favoriteTracks = [];
  List<PlaylistEntity> playlists = [];
  List<TrackEntity> popularTracks = [];
  List<HeroSlideEntity> heroSlides = [];
  List<VideoEntity> videos = [];

  // ── Online presence ────────────────────────────────────────────────
  int onlineCount = 0;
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

  List<TrackEntity> get currentAlbumTracks {
    if (selectedAlbum == null) return [];
    return tracks.where((t) => t.albumIds.contains(selectedAlbum!.id)).toList();
  }

  bool isTrackPremium(TrackEntity track) {
    for (final album in albums) {
      if (album.isPremium && track.albumIds.contains(album.id)) return true;
    }
    return false;
  }

  List<TrackEntity> get playableTracks =>
      tracks.where((track) => !isTrackPremium(track)).toList();

  List<TrackEntity> get playablePopularTracks =>
      popularTracks.where((track) => !isTrackPremium(track)).toList();

  List<TrackEntity> selectedPlaylistTracks = [];

  late Future<void> initializationDone;

  MusicViewModel(this.playerEngine) {
    playerEngine.isTrackBlocked = isTrackPremium;
    playerEngine.onBlockedPremiumPlay = () {
      AppFeedback.showSnack(
        'This song is locked because it belongs to a premium album.',
      );
    };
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
    final socketUrl = ApiService.baseUrl.replaceFirst(RegExp(r'/api/?$'), '');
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
    initializationDone = _loadData();
    return initializationDone;
  }

  Future<void> _loadData() async {
    // ── Step 1: show cached data instantly ──────────────────────────────
    albums = await db.getAllAlbums();
    tracks = await db.getAllTracks();
    owners = await db.getAllOwners();
    heroSlides = await db.getAllHeroSlides();
    videos = await db.getAllVideos();
    downloadedTracks = await db.getDownloadedTracks();
    favoriteTracks = await db.getFavoriteTracks();
    playlists = await db.getAllPlaylists();
    if (selectedPlaylist != null) {
      selectedPlaylistTracks = await db.getTracksForPlaylist(
        selectedPlaylist!.id,
      );
    }
    await _reconcileDownloads();
    _pauseIfPremiumCurrent();
    notifyListeners(); // ← UI renders immediately with cached data

    // ── Step 2: sync from API in background, write to cache, refresh UI ─
    isSyncing = true;
    syncError = null;
    notifyListeners();

    try {
      await db.syncFromApi(); // fetch → store to SQLite (owners included)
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
      playlists = await db.getAllPlaylists();
      if (selectedPlaylist != null) {
        selectedPlaylistTracks = await db.getTracksForPlaylist(
          selectedPlaylist!.id,
        );
      }
      await _loadPopularTracks();
      await _reconcileDownloads();
      _pauseIfPremiumCurrent();
    } catch (e) {
      syncError = "Failed to sync: $e";
      print(syncError);
    } finally {
      isSyncing = false;
      notifyListeners(); // ← UI refreshes silently with fresh data or error state
    }
  }

  void _pauseIfPremiumCurrent() {
    final current = playerEngine.playerState.currentTrack;
    if (current != null && isTrackPremium(current)) {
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
    popularTracks = popularTracks.map(withDownloadFlag).toList();
    selectedPlaylistTracks = selectedPlaylistTracks
        .map(withDownloadFlag)
        .toList();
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

  Future<void> _loadPopularTracks() async {
    final prefs = await SharedPreferences.getInstance();
    final cacheKey = 'popular_tracks_cache';
    final timeKey = 'popular_tracks_timestamp';

    final cachedTimeStr = prefs.getString(timeKey);
    final cachedData = prefs.getString(cacheKey);

    bool fetchFromServer = true;

    if (cachedTimeStr != null && cachedData != null) {
      final cachedTime = DateTime.parse(cachedTimeStr);
      final difference = DateTime.now().difference(cachedTime);
      if (difference.inDays < 1) {
        fetchFromServer = false;
        try {
          final List<dynamic> jsonList = json.decode(cachedData);
          popularTracks = jsonList.map((j) => TrackEntity.fromMap(j)).toList();
        } catch (e) {
          fetchFromServer = true; // fallback
        }
      }
    }

    if (fetchFromServer) {
      final tracks = await ApiService.fetchPopularTracks();
      if (tracks.isNotEmpty) {
        popularTracks = tracks;
        prefs.setString(timeKey, DateTime.now().toIso8601String());
        prefs.setString(
          cacheKey,
          json.encode(tracks.map((t) => t.toMap()).toList()),
        );
      }
    }

    // Merge local state (isDownloaded, isFavorite) to popular tracks
    final Map<String, TrackEntity> existingTrackMap = {
      for (var t in this.tracks) t.id: t,
    };
    popularTracks = popularTracks.map((pt) {
      if (existingTrackMap.containsKey(pt.id)) {
        final existing = existingTrackMap[pt.id]!;
        return pt.copyWith(
          isDownloaded: existing.isDownloaded,
          isFavorite: existing.isFavorite,
        );
      }
      return pt;
    }).toList();
  }

  void selectTab(AppTab tab) {
    currentTab = tab;
    selectedAlbum = null;
    // keep selectedPlaylist cleared but not used in UI
    selectedPlaylist = null;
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

  void selectPlaylist(PlaylistEntity? playlist) async {
    selectedPlaylist = playlist;
    if (playlist != null) {
      selectedPlaylistTracks = await db.getTracksForPlaylist(playlist.id);
    } else {
      selectedPlaylistTracks = [];
    }
    notifyListeners();
  }

  void playTrack(TrackEntity track, {List<TrackEntity>? playlistContext}) {
    if (isTrackPremium(track)) {
      AppFeedback.showSnack(
        'This song is locked because it belongs to a premium album.',
      );
      return;
    }
    final queue = (playlistContext ?? [track])
        .where((item) => !isTrackPremium(item))
        .toList();
    if (!queue.any((item) => item.id == track.id)) {
      queue.insert(0, track);
    }
    playerEngine.playTrack(track, queue: queue);
  }

  Future<void> toggleDownload(TrackEntity track) {
    if (!track.isDownloaded && isTrackPremium(track)) {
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

    AppFeedback.showSnack('Downloading "${track.title}"...');
    final downloaded = await manager.download(
      trackId: track.id,
      remoteUrl: remoteUrl,
    );
    if (!downloaded) {
      AppFeedback.showSnack('Download failed. Check your connection.');
      return;
    }

    await db.updateDownloadStatus(track.id, true);
    await _refreshDownloadedState();
    AppFeedback.showSnack('"${track.title}" is available offline.');
  }

  Future<void> toggleFavorite(TrackEntity track) async {
    await db.updateFavoriteStatus(track.id, !track.isFavorite);
    await _loadData();
  }

  void setCreatePlaylistDialogOpen(bool open) {
    isCreatePlaylistDialogOpen = open;
    notifyListeners();
  }

  void setTrackToAddToPlaylist(TrackEntity? track) {
    trackToAddToPlaylist = track;
    notifyListeners();
  }

  Future<void> createPlaylist(String name, String description) async {
    final newPlaylist = PlaylistEntity(
      id: "pl_${DateTime.now().millisecondsSinceEpoch}",
      name: name,
      description: description,
    );
    await ApiService.createPlaylist(newPlaylist);
    await db.insertPlaylist(newPlaylist);
    setCreatePlaylistDialogOpen(false);
    await _loadData();
  }

  Future<void> addTrackToPlaylist(String playlistId, String trackId) async {
    await ApiService.addTrackToPlaylist(playlistId, trackId);
    await db.insertPlaylistTrack(playlistId, trackId);
    setTrackToAddToPlaylist(null);
    if (selectedPlaylist?.id == playlistId) {
      selectedPlaylistTracks = await db.getTracksForPlaylist(playlistId);
    }
    notifyListeners();
  }

  Future<void> removeTrackFromPlaylist(
    String playlistId,
    String trackId,
  ) async {
    await ApiService.removeTrackFromPlaylist(playlistId, trackId);
    await db.deletePlaylistTrack(playlistId, trackId);
    if (selectedPlaylist?.id == playlistId) {
      selectedPlaylistTracks = await db.getTracksForPlaylist(playlistId);
    }
    notifyListeners();
  }

  void toggleKaraokeMode() {
    playerEngine.toggleKaraokeMode();
  }
}
