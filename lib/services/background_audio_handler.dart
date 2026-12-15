import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart';

class BackgroundTrackInfo {
  final String id;
  final String title;
  final String album;
  final String artist;
  final String genre;
  final Uri? artUri;
  final Duration duration;

  const BackgroundTrackInfo({
    required this.id,
    required this.title,
    required this.album,
    required this.artist,
    this.genre = '',
    this.artUri,
    this.duration = Duration.zero,
  });
}

class BackgroundAudioHandler extends BaseAudioHandler {
  static final BackgroundAudioHandler instance =
      BackgroundAudioHandler._internal();

  BackgroundAudioHandler._internal();

  VoidCallback? onPlay;
  VoidCallback? onPause;
  VoidCallback? onStop;
  VoidCallback? onSkipToNext;
  VoidCallback? onSkipToPrevious;
  void Function(Duration position)? onSeek;
  VoidCallback? onFastForward;
  VoidCallback? onRewind;
  void Function(bool looping)? onSetLooping;
  void Function(bool shuffling)? onSetShuffling;

  void attach({
    required VoidCallback play,
    required VoidCallback pause,
    required VoidCallback stop,
    required VoidCallback skipToNext,
    required VoidCallback skipToPrevious,
    required void Function(Duration position) seek,
    required VoidCallback fastForward,
    required VoidCallback rewind,
    required void Function(bool looping) setLooping,
    required void Function(bool shuffling) setShuffling,
  }) {
    onPlay = play;
    onPause = pause;
    onStop = stop;
    onSkipToNext = skipToNext;
    onSkipToPrevious = skipToPrevious;
    onSeek = seek;
    onFastForward = fastForward;
    onRewind = rewind;
    onSetLooping = setLooping;
    onSetShuffling = setShuffling;
  }

  Future<void> update({
    required BackgroundTrackInfo? track,
    required bool playing,
    required Duration position,
    required bool looping,
    required bool shuffling,
  }) async {
    if (track == null) {
      mediaItem.add(null);
      queue.add(const <MediaItem>[]);
      playbackState.add(
        PlaybackState(
          processingState: AudioProcessingState.idle,
          playing: false,
          controls: const <MediaControl>[],
          updatePosition: Duration.zero,
          queueIndex: null,
        ),
      );
      return;
    }

    final item = MediaItem(
      id: track.id,
      title: track.title,
      album: track.album,
      artist: track.artist,
      genre: track.genre.isEmpty ? null : track.genre,
      duration: track.duration,
      artUri: track.artUri,
      playable: true,
    );
    mediaItem.add(item);
    queue.add(<MediaItem>[item]);

    playbackState.add(
      PlaybackState(
        processingState: AudioProcessingState.ready,
        playing: playing,
        updatePosition: position,
        bufferedPosition: Duration.zero,
        controls: <MediaControl>[
          MediaControl.skipToPrevious,
          if (playing) MediaControl.pause else MediaControl.play,
          MediaControl.skipToNext,
          MediaControl.stop,
        ],
        androidCompactActionIndices: const <int>[0, 1, 2],
        systemActions: const <MediaAction>{
          MediaAction.play,
          MediaAction.pause,
          MediaAction.stop,
          MediaAction.skipToNext,
          MediaAction.skipToPrevious,
          MediaAction.seek,
          MediaAction.fastForward,
          MediaAction.rewind,
        },
        repeatMode: looping
            ? AudioServiceRepeatMode.one
            : AudioServiceRepeatMode.none,
        shuffleMode: shuffling
            ? AudioServiceShuffleMode.all
            : AudioServiceShuffleMode.none,
        // The Android queue only contains the current item, so the active
        // index must be 0 even when the app's internal playlist index is > 0.
        queueIndex: 0,
      ),
    );
  }

  @override
  Future<void> play() async {
    onPlay?.call();
  }

  @override
  Future<void> pause() async {
    onPause?.call();
  }

  @override
  Future<void> stop() async {
    onStop?.call();
    await super.stop();
  }

  @override
  Future<void> skipToNext() async {
    onSkipToNext?.call();
  }

  @override
  Future<void> skipToPrevious() async {
    onSkipToPrevious?.call();
  }

  @override
  Future<void> seek(Duration position) async {
    onSeek?.call(position);
  }

  @override
  Future<void> fastForward() async {
    onFastForward?.call();
  }

  @override
  Future<void> rewind() async {
    onRewind?.call();
  }

  @override
  Future<void> setRepeatMode(AudioServiceRepeatMode repeatMode) async {
    onSetLooping?.call(repeatMode == AudioServiceRepeatMode.one);
  }

  @override
  Future<void> setShuffleMode(AudioServiceShuffleMode shuffleMode) async {
    onSetShuffling?.call(shuffleMode != AudioServiceShuffleMode.none);
  }
}
