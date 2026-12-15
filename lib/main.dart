import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:provider/provider.dart';
import 'package:rawang_melodies/data/local/entity/entities.dart';
import 'package:rawang_melodies/player/audio_player_engine.dart';
import 'package:rawang_melodies/services/background_audio_handler.dart';
import 'package:rawang_melodies/services/push_notification_service.dart';
import 'package:rawang_melodies/ui/app_feedback.dart';
import 'package:rawang_melodies/ui/components/full_screen_player_modal.dart';
import 'package:rawang_melodies/ui/components/mini_player_bar.dart';
import 'package:rawang_melodies/ui/screens/album_detail_screen.dart';
import 'package:rawang_melodies/ui/screens/albums_screen.dart';
import 'package:rawang_melodies/ui/screens/community_chat_screen.dart';
import 'package:rawang_melodies/ui/screens/contribute_screen.dart';
import 'package:rawang_melodies/ui/screens/home_screen.dart';
import 'package:rawang_melodies/ui/screens/offline_screen.dart';
import 'package:rawang_melodies/ui/screens/owners_screen.dart';
import 'package:rawang_melodies/ui/screens/payment_detail_screen.dart';
import 'package:rawang_melodies/ui/screens/search_screen.dart';
import 'package:rawang_melodies/ui/screens/video_player_screen.dart';
import 'package:rawang_melodies/ui/screens/settings/settings_screen.dart';
import 'package:rawang_melodies/ui/screens/videos_screen.dart';
import 'package:rawang_melodies/ui/screens/auth/auth_gate.dart';
import 'package:rawang_melodies/ui/screens/auth/login_screen.dart';
import 'package:rawang_melodies/ui/screens/splash_screen.dart';
import 'package:rawang_melodies/ui/theme.dart';
import 'package:rawang_melodies/viewmodels/auth_view_model.dart';
import 'package:rawang_melodies/viewmodels/chat_view_model.dart';
import 'package:rawang_melodies/viewmodels/music_view_model.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await dotenv.load(fileName: '.env');

  if (defaultTargetPlatform == TargetPlatform.android) {
    try {
      await AudioService.init(
        builder: () => BackgroundAudioHandler.instance,
        config: const AudioServiceConfig(
          androidNotificationChannelId:
              'com.example.rawang_melodies.audio.playback',
          androidNotificationChannelName: 'Music playback',
          androidNotificationChannelDescription:
              'Rvwang Melodies playback controls and track info',
          androidNotificationIcon: 'drawable/ic_notification',
          androidNotificationOngoing: false,
          androidStopForegroundOnPause: false,
          androidShowNotificationBadge: false,
          notificationColor: Color(0xFF3ECF8E),
          artDownscaleWidth: 512,
          artDownscaleHeight: 512,
        ),
      );
    } catch (e) {
      debugPrint('Audio service initialization failed: $e');
    }

    try {
      await Firebase.initializeApp();
      PushNotificationService.registerBackgroundHandler();
    } catch (e) {
      debugPrint('Firebase initialization failed: $e');
    }
  }

  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => AudioPlayerEngine()),
        ChangeNotifierProxyProvider<AudioPlayerEngine, MusicViewModel>(
          create: (context) => MusicViewModel(
            Provider.of<AudioPlayerEngine>(context, listen: false),
          ),
          update: (context, engine, previous) =>
              previous ?? MusicViewModel(engine),
        ),
        ChangeNotifierProvider(create: (_) => ChatViewModel()),
        ChangeNotifierProvider(create: (_) => AuthViewModel()),
      ],
      child: const RawangMusicApp(),
    ),
  );

  if (defaultTargetPlatform == TargetPlatform.android) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(PushNotificationService.instance.initialize());
    });
  }
}

class RawangMusicApp extends StatelessWidget {
  const RawangMusicApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Rvwang Melodies',
      navigatorKey: AppFeedback.navigatorKey,
      scaffoldMessengerKey: AppFeedback.scaffoldMessengerKey,
      theme: AppTheme.lightTheme,
      darkTheme: AppTheme.darkTheme,
      home: const SplashScreen(nextScreen: AuthGate()),
      debugShowCheckedModeBanner: false,
    );
  }
}

class MainScreen extends StatefulWidget {
  const MainScreen({super.key});

  @override
  State<MainScreen> createState() => _MainScreenState();
}

class _MainScreenState extends State<MainScreen> {
  late final MusicViewModel _musicViewModel;
  late final AuthViewModel _authViewModel;
  late final AppLifecycleListener _lifecycleListener;
  bool _isSearchOpen = false;

  @override
  void initState() {
    super.initState();
    _musicViewModel = context.read<MusicViewModel>();
    _authViewModel = context.read<AuthViewModel>();
    _lifecycleListener = AppLifecycleListener(
      onResume: () {
        unawaited(_authViewModel.refreshCurrentUser());
        unawaited(_musicViewModel.refreshFromServer());
      },
    );
  }

  @override
  void dispose() {
    _lifecycleListener.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    await Future.wait([
      _musicViewModel.refreshFromServer(force: true),
      _authViewModel.refreshCurrentUser(),
    ]);
    if (!mounted || _musicViewModel.syncError == null) return;
    AppFeedback.showSnack('Could not refresh. Check your connection.');
  }

  void _showLoginPrompt(BuildContext context) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Login required'),
        content: const Text(
          'Streaming needs a free account. Log in or register, then buy any premium album once to keep it permanently.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Later'),
          ),
          ElevatedButton(
            onPressed: () {
              Navigator.of(ctx).pop();
              Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => LoginScreen(
                    onLoginSuccess: () {
                      _musicViewModel.selectTab(AppTab.home);
                      Navigator.of(context).pop();
                    },
                    onGuest: () => Navigator.of(context).pop(),
                  ),
                ),
              );
            },
            child: const Text('Login / Register'),
          ),
        ],
      ),
    );
  }

  void _openSearch() {
    setState(() => _isSearchOpen = true);
  }

  void _openProfile(BuildContext context) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => Scaffold(
          appBar: AppBar(title: const Text('Profile')),
          body: const SafeArea(child: SettingsScreen()),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final musicViewModel = context.watch<MusicViewModel>();
    final chatViewModel = context.watch<ChatViewModel>();
    final authViewModel = context.watch<AuthViewModel>();

    // Paywall: guests can browse but streaming needs a (free) account.
    final engine = musicViewModel.playerEngine;
    engine.requireLogin = !authViewModel.isLoggedIn;
    engine.onBlockedPlay = () => _showLoginPrompt(context);

    final user = authViewModel.currentUser;
    final chatSenderName = (user?.name.trim().isNotEmpty ?? false)
        ? user!.name.trim()
        : 'Rawang Music Lover';
    final unreadChatCount = chatViewModel.unreadCountFor(chatSenderName);
    musicViewModel.updatePresenceIdentity(user);
    musicViewModel.updatePurchasedAlbumIds(user?.purchasedAlbumIds ?? const []);

    return PopScope(
      canPop: !_isSearchOpen,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop && _isSearchOpen) {
          setState(() => _isSearchOpen = false);
        }
      },
      child: Scaffold(
        body: SafeArea(
          child: Column(
            children: [
              Expanded(
                child: Stack(
                  children: [
                    IndexedStack(
                      index: musicViewModel.currentTab.index,
                      children: _buildAllScreens(
                        context,
                        musicViewModel,
                        chatViewModel,
                        user,
                        chatSenderName,
                      ),
                    ),
                    if (_isSearchOpen)
                      Positioned.fill(
                        child: SearchScreen(
                          onClose: () => setState(() => _isSearchOpen = false),
                        ),
                      ),
                  ],
                ),
              ),
              Consumer<AudioPlayerEngine>(
                builder: (context, player, child) {
                  final state = player.playerState;
                  final track = state.currentTrack;
                  if (track == null) return const SizedBox.shrink();

                  String? coverImage;
                  for (final album in musicViewModel.albums) {
                    if (album.id == track.albumId) {
                      coverImage = album.coverImage;
                      break;
                    }
                  }

                  return MiniPlayerBar(
                    playerState: state,
                    albumCoverImage: coverImage,
                    onTogglePlayPause: player.togglePlayPause,
                    onNext: player.playNext,
                    onDismiss: player.stopPlayback,
                    onExpandPlayer: () {
                      showModalBottomSheet(
                        context: context,
                        isScrollControlled: true,
                        backgroundColor: Colors.transparent,
                        builder: (context) {
                          return Consumer<AudioPlayerEngine>(
                            builder: (context, player, child) {
                              final state = player.playerState;
                              final track = state.currentTrack;
                              final albumsById = {
                                for (final album in musicViewModel.albums)
                                  album.id: album,
                              };
                              String? coverImage;
                              if (track != null) {
                                for (final album in musicViewModel.albums) {
                                  if (album.id == track.albumId) {
                                    coverImage = album.coverImage;
                                    break;
                                  }
                                }
                              }

                              final coverImages = <String>[];
                              if (track != null) {
                                final seenCovers = <String>{};
                                for (final albumId in track.albumIds) {
                                  final cover =
                                      albumsById[albumId]?.coverImage.trim() ??
                                      '';
                                  if (cover.isNotEmpty &&
                                      seenCovers.add(cover)) {
                                    coverImages.add(cover);
                                  }
                                }
                                final primaryCover = coverImage?.trim() ?? '';
                                if (coverImages.isEmpty &&
                                    primaryCover.isNotEmpty) {
                                  coverImages.add(primaryCover);
                                }
                              }

                              return FullScreenPlayerModal(
                                playerState: state,
                                albumCoverImages: coverImages,
                                onDismiss: () => Navigator.pop(context),
                                onTogglePlayPause: player.togglePlayPause,
                                onNext: player.playNext,
                                onPrevious: player.playPrevious,
                                onSeekTo: player.seekTo,
                                onSeekRelative: player.seekRelative,
                                onToggleLoop: player.toggleLoop,
                                onToggleShuffle: player.toggleShuffle,
                                onToggleKaraokeMode:
                                    musicViewModel.toggleKaraokeMode,
                              );
                            },
                          );
                        },
                      );
                    },
                  );
                },
              ),
            ],
          ),
        ),
        bottomNavigationBar: NavigationBar(
          selectedIndex: musicViewModel.currentTab.index,
          onDestinationSelected: (index) {
            if (_isSearchOpen) setState(() => _isSearchOpen = false);
            final tab = AppTab.values[index];
            chatViewModel.setChatVisible(tab == AppTab.chat);
            musicViewModel.selectTab(tab);
          },
          destinations: [
            const NavigationDestination(icon: Icon(Icons.home), label: 'Home'),
            const NavigationDestination(
              icon: Icon(Icons.album),
              label: 'Albums',
            ),
            const NavigationDestination(
              icon: Icon(Icons.play_circle_outline),
              selectedIcon: Icon(Icons.play_circle),
              label: 'Videos',
            ),
            const NavigationDestination(
              icon: Icon(Icons.offline_pin),
              label: 'Offline',
            ),
            NavigationDestination(
              icon: Badge(
                isLabelVisible: unreadChatCount > 0,
                backgroundColor: Colors.red,
                textColor: Colors.white,
                label: Text(unreadChatCount > 99 ? '99+' : '$unreadChatCount'),
                child: const Icon(Icons.chat),
              ),
              label: 'Chat',
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _buildAllScreens(
    BuildContext context,
    MusicViewModel viewModel,
    ChatViewModel chatViewModel,
    UserEntity? user,
    String chatSenderName,
  ) {
    return [
      // AppTab.home (index 0)
      viewModel.homeSelectedAlbum != null
          ? AlbumDetailScreen(
              album: viewModel.homeSelectedAlbum!,
              tracks: viewModel.tracksForAlbum(viewModel.homeSelectedAlbum!),
              owners: viewModel.owners,
              currentPlayingTrackId:
                  viewModel.playerEngine.playerState.currentTrack?.id,
              onBack: () => viewModel.selectHomeAlbum(null),
              onRefresh: _refresh,
              onPlayTrack: (track, ctx) =>
                  viewModel.playTrack(track, playlistContext: ctx),
              onPlayAll: () {
                final albumTracks = viewModel.tracksForAlbum(
                  viewModel.homeSelectedAlbum!,
                );
                if (albumTracks.isNotEmpty) {
                  viewModel.playTrack(
                    albumTracks.first,
                    playlistContext: albumTracks,
                  );
                }
              },
              onPurchaseAlbum: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) =>
                      PaymentDetailScreen(album: viewModel.homeSelectedAlbum!),
                ),
              ),
              onToggleDownload: viewModel.toggleDownload,
              onToggleFavorite: viewModel.toggleFavorite,
              isTrackLocked: viewModel.isTrackLocked,
              isAlbumUnlocked: viewModel.isAlbumUnlocked(
                viewModel.homeSelectedAlbum!,
              ),
            )
          : HomeScreen(
              albums: viewModel.albums,
              tracks: viewModel.tracks,
              isAlbumPurchased: viewModel.isAlbumPurchased,
              owners: viewModel.owners,
              heroSlides: viewModel.heroSlides,
              videos: viewModel.videos,
              currentPlayingTrackId:
                  viewModel.playerEngine.playerState.currentTrack?.id,
              onSelectAlbum: (album) => viewModel.selectHomeAlbum(album),
              onPlayVideo: (video) {
                // Pause any audio so it never plays over the video (YouTube ToS:
                // no background/overlapping playback).
                viewModel.playerEngine.pausePlayback();
                Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => VideoPlayerScreen(video: video),
                  ),
                );
              },
              onPlayTrack: (track, ctx) =>
                  viewModel.playTrack(track, playlistContext: ctx),
              onToggleDownload: viewModel.toggleDownload,
              onToggleFavorite: viewModel.toggleFavorite,
              onlineCount: viewModel.onlineCount,
              onlineNames: viewModel.onlineNames,
              onOpenAddSongDialog: () {
                Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const ContributeScreen()),
                );
              },
              onFilterByOwner: (filter) {
                if (filter == "ALL") {
                  viewModel.setOwnerFilter("ALL");
                } else {
                  viewModel.setOwnerNameFilter(filter);
                }
                viewModel.selectTab(AppTab.albums);
              },
              onSeeAllOwners: () {
                Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => OwnersScreen(owners: viewModel.owners),
                  ),
                );
              },
              onSeeAllAlbums: () => viewModel.selectTab(AppTab.albums),
              onOpenSearch: _openSearch,
              onRefresh: _refresh,
              user: user,
              onOpenProfile: () => _openProfile(context),
            ),

      // AppTab.albums (index 1)
      viewModel.selectedAlbum != null
          ? AlbumDetailScreen(
              album: viewModel.selectedAlbum!,
              tracks: viewModel.currentAlbumTracks,
              owners: viewModel.owners,
              currentPlayingTrackId:
                  viewModel.playerEngine.playerState.currentTrack?.id,
              onBack: () => viewModel.selectAlbum(null),
              onRefresh: _refresh,
              onPlayTrack: (track, ctx) =>
                  viewModel.playTrack(track, playlistContext: ctx),
              onPlayAll: () {
                if (viewModel.currentAlbumTracks.isNotEmpty) {
                  viewModel.playTrack(
                    viewModel.currentAlbumTracks.first,
                    playlistContext: viewModel.currentAlbumTracks,
                  );
                }
              },
              onPurchaseAlbum: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) =>
                      PaymentDetailScreen(album: viewModel.selectedAlbum!),
                ),
              ),
              onToggleDownload: viewModel.toggleDownload,
              onToggleFavorite: viewModel.toggleFavorite,
              isTrackLocked: viewModel.isTrackLocked,
              isAlbumUnlocked: viewModel.isAlbumUnlocked(
                viewModel.selectedAlbum!,
              ),
            )
          : AlbumsScreen(
              albums: viewModel.filteredAlbums,
              tracks: viewModel.tracks,
              searchQuery: viewModel.searchQuery,
              selectedOwnerFilter: viewModel.selectedOwnerFilter,
              isAlbumPurchased: viewModel.isAlbumPurchased,
              onSearchQueryChange: viewModel.updateSearchQuery,
              onOwnerFilterChange: viewModel.setOwnerFilter,
              onSelectAlbum: viewModel.selectAlbum,
              onRefresh: _refresh,
            ),

      // AppTab.videos (index 2)
      VideosScreen(
        videos: viewModel.videos,
        onRefresh: _refresh,
        onPlayVideo: (video) {
          viewModel.playerEngine.pausePlayback();
          Navigator.of(context).push(
            MaterialPageRoute(builder: (_) => VideoPlayerScreen(video: video)),
          );
        },
      ),

      // AppTab.offline (index 3) - Favorites + Downloaded fused
      OfflineScreen(
        downloadedTracks: viewModel.downloadedTracks,
        favoriteTracks: viewModel.favoriteTracks,
        currentPlayingTrackId:
            viewModel.playerEngine.playerState.currentTrack?.id,
        onRefresh: _refresh,
        onPlayTrack: (track, ctx) =>
            viewModel.playTrack(track, playlistContext: ctx),
        onToggleDownload: viewModel.toggleDownload,
        onToggleFavorite: viewModel.toggleFavorite,
      ),

      // AppTab.chat (index 4)
      CommunityChatScreen(
        messages: chatViewModel.messages,
        senderName: chatSenderName,
        isActive: viewModel.currentTab == AppTab.chat,
        onSendMessage: chatViewModel.sendMessage,
        onLoadMore: chatViewModel.loadMoreMessages,
      ),
    ];
  }
}
