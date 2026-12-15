import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:rawang_melodies/player/audio_player_engine.dart';
import 'package:rawang_melodies/data/remote/api_service.dart';
import 'package:rawang_melodies/services/lyrics_pdf.dart';
import 'package:rawang_melodies/ui/components/lucide_mic_vocal_icon.dart';

class _LyricLine {
  final Duration time;
  final String text;
  _LyricLine(this.time, this.text);
}

class _ParsedLyrics {
  final List<_LyricLine> lines;
  final bool isTimed;
  _ParsedLyrics(this.lines, {required this.isTimed});
}

enum _PlayerView { song, lyrics }

class FullScreenPlayerModal extends StatefulWidget {
  final PlayerStateData playerState;
  final List<String> albumCoverImages;
  final VoidCallback onDismiss;
  final VoidCallback onTogglePlayPause;
  final VoidCallback onNext;
  final VoidCallback onPrevious;
  final void Function(int) onSeekTo;
  final void Function(int) onSeekRelative;
  final VoidCallback onToggleLoop;
  final VoidCallback onToggleShuffle;
  final VoidCallback onToggleKaraokeMode;

  const FullScreenPlayerModal({
    super.key,
    required this.playerState,
    required this.albumCoverImages,
    required this.onDismiss,
    required this.onTogglePlayPause,
    required this.onNext,
    required this.onPrevious,
    required this.onSeekTo,
    required this.onSeekRelative,
    required this.onToggleLoop,
    required this.onToggleShuffle,
    required this.onToggleKaraokeMode,
  });

  @override
  State<FullScreenPlayerModal> createState() => _FullScreenPlayerModalState();
}

class _FullScreenPlayerModalState extends State<FullScreenPlayerModal> {
  bool _exportingPdf = false;
  _PlayerView _activeView = _PlayerView.song;
  final ScrollController _lyricsScrollController = ScrollController();
  final List<GlobalKey> _lyricKeys = <GlobalKey>[];
  String? _lyricKeysTrackId;
  int _lastScrolledLyricIndex = -1;
  static const int _coverPageAnchor = 100000;
  static const double _maxCoverSize = 330;
  int _coverIndex = 0;
  bool _coverPageNeedsReset = false;
  Timer? _coverTimer;
  late final PageController _coverPageController;

  @override
  void initState() {
    super.initState();
    // Warm the PDF fonts in the background so lyric export feels instant.
    LyricsPdf.warmup();
    _coverPageController = PageController(
      initialPage: _coverStartPageFor(_coverCount),
    );
    _startCoverTimer();
  }

  @override
  void didUpdateWidget(FullScreenPlayerModal oldWidget) {
    super.didUpdateWidget(oldWidget);
    final trackChanged =
        oldWidget.playerState.currentTrack?.id !=
        widget.playerState.currentTrack?.id;
    final coversChanged = !listEquals(
      oldWidget.albumCoverImages,
      widget.albumCoverImages,
    );
    if (trackChanged || coversChanged) {
      _coverIndex = 0;
      _coverPageNeedsReset = true;
      _resetCoverPage();
      _startCoverTimer();
    }
  }

  @override
  void dispose() {
    _coverTimer?.cancel();
    _coverPageController.dispose();
    _lyricsScrollController.dispose();
    super.dispose();
  }

  int get _coverCount =>
      widget.albumCoverImages.where((path) => path.trim().isNotEmpty).length;

  int _coverStartPageFor(int count) {
    if (count <= 1) return 0;
    return _coverPageAnchor - (_coverPageAnchor % count);
  }

  void _resetCoverPage() {
    final startPage = _coverStartPageFor(_coverCount);
    if (_coverPageController.hasClients) {
      _coverPageController.jumpToPage(startPage);
      _coverPageNeedsReset = false;
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_coverPageController.hasClients) return;
      _coverPageController.jumpToPage(startPage);
      _coverPageNeedsReset = false;
    });
  }

  void _startCoverTimer() {
    _coverTimer?.cancel();
    if (_activeView == _PlayerView.lyrics || _coverCount <= 1) return;
    _coverTimer = Timer.periodic(const Duration(seconds: 15), (_) {
      if (!mounted || !_coverPageController.hasClients) return;
      _coverPageController.nextPage(
        duration: const Duration(milliseconds: 500),
        curve: Curves.easeInOutCubic,
      );
    });
  }

  String _formatDuration(int seconds) {
    final mins = seconds ~/ 60;
    final secs = seconds % 60;
    return '$mins:${secs.toString().padLeft(2, '0')}';
  }

  double _coverSizeFor(BoxConstraints constraints) =>
      constraints.maxWidth > _maxCoverSize
      ? _maxCoverSize
      : constraints.maxWidth;

  Future<void> _exportLyricsPdf() async {
    if (_exportingPdf) return;
    final track = widget.playerState.currentTrack;
    if (track == null || track.lyrics.trim().isEmpty) return;
    setState(() => _exportingPdf = true);
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => const Center(child: CircularProgressIndicator()),
    );
    try {
      await LyricsPdf.exportTrack(track);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
        );
      }
    } finally {
      if (mounted) {
        Navigator.of(context, rootNavigator: true).pop();
        setState(() => _exportingPdf = false);
      }
    }
  }

  _ParsedLyrics _parseLyrics(String lyrics) {
    final lines = lyrics.split('\n');
    final result = <_LyricLine>[];
    final timestampPattern = RegExp(
      r'^\[\s*(\d{1,3}):(\d{1,2})(?::(\d{1,2}))?(?:[.,](\d{1,3}))?\s*\]',
    );
    var lastTime = Duration.zero;
    var isTimed = false;

    for (var line in lines) {
      line = line.trim();
      if (line.isEmpty) continue;

      final timestamp = timestampPattern.firstMatch(line);
      if (timestamp != null) {
        final text = line.substring(timestamp.end).trim();
        if (text.isEmpty) continue;

        final first = int.tryParse(timestamp.group(1) ?? '') ?? 0;
        final second = int.tryParse(timestamp.group(2) ?? '') ?? 0;
        final third = timestamp.group(3);
        final fraction = timestamp.group(4) ?? '';
        final milliseconds = fraction.isEmpty
            ? 0
            : (int.tryParse(fraction) ?? 0) *
                  (fraction.length == 2
                      ? 10
                      : fraction.length == 1
                      ? 100
                      : 1);
        final time = third != null
            ? Duration(
                hours: first,
                minutes: second,
                seconds: int.tryParse(third) ?? 0,
                milliseconds: milliseconds,
              )
            : Duration(
                minutes: first,
                seconds: second,
                milliseconds: milliseconds,
              );

        result.add(_LyricLine(time, text));
        lastTime = time;
        isTimed = true;
      } else {
        lastTime += const Duration(milliseconds: 100);
        result.add(_LyricLine(lastTime, line));
      }
    }

    return _ParsedLyrics(result, isTimed: isTimed);
  }

  bool _isLyricIndicator(String text) {
    final normalized = text
        .replaceAll(RegExp(r'[#*]+'), ' ')
        .trim()
        .replaceAll(RegExp(r'\s+'), ' ')
        .toUpperCase();
    if (normalized.isEmpty) return false;
    const indicators = {
      'INTRO',
      'V1',
      'V2',
      'V3',
      'V4',
      'CHO',
      'SOLO',
      'CHO SOLO',
      'PRE',
      'ENDING',
    };
    return indicators.contains(normalized);
  }

  int _currentLyricIndex(List<_LyricLine> lines, int currentPosMs) {
    for (int i = lines.length - 1; i >= 0; i--) {
      if (currentPosMs >= lines[i].time.inMilliseconds) {
        return i;
      }
    }
    return -1;
  }

  void _switchView(_PlayerView view) {
    if (_activeView == view) return;
    setState(() {
      _activeView = view;
      if (view == _PlayerView.lyrics) {
        _lastScrolledLyricIndex = -1;
        _coverTimer?.cancel();
      }
    });
    if (view == _PlayerView.song) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (_coverPageNeedsReset) {
          _resetCoverPage();
        }
        _startCoverTimer();
      });
    }
  }

  void _ensureLyricKeys(List<_LyricLine> lines) {
    final trackId = widget.playerState.currentTrack?.id ?? '';
    if (_lyricKeysTrackId == trackId && _lyricKeys.length == lines.length) {
      return;
    }
    _lyricKeysTrackId = trackId;
    _lyricKeys
      ..clear()
      ..addAll(List.generate(lines.length, (_) => GlobalKey()));
    _lastScrolledLyricIndex = -1;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _lyricsScrollController.hasClients) {
        _lyricsScrollController.jumpTo(0);
      }
    });
  }

  void _scrollToActiveLyric(int index) {
    if (_activeView != _PlayerView.lyrics) return;
    if (index < 0 || index >= _lyricKeys.length) return;
    if (index == _lastScrolledLyricIndex) return;
    _lastScrolledLyricIndex = index;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final lyricContext = _lyricKeys[index].currentContext;
      if (lyricContext == null) return;
      Scrollable.ensureVisible(
        lyricContext,
        alignment: 0.42,
        duration: const Duration(milliseconds: 280),
        curve: Curves.easeOut,
      );
    });
  }

  Widget _buildViewSwitch() {
    Widget buildOption(_PlayerView view, String label) {
      final isActive = _activeView == view;
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => _switchView(view),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOut,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
          decoration: BoxDecoration(
            color: isActive ? Colors.white : Colors.transparent,
            borderRadius: BorderRadius.circular(999),
            boxShadow: isActive
                ? [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.22),
                      blurRadius: 6,
                      offset: const Offset(0, 2),
                    ),
                  ]
                : null,
          ),
          child: AnimatedDefaultTextStyle(
            duration: const Duration(milliseconds: 200),
            curve: Curves.easeOut,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: isActive ? Colors.black : const Color(0xFFA3A3A3),
            ),
            child: Text(label),
          ),
        ),
      );
    }

    return Center(
      child: Container(
        padding: const EdgeInsets.all(2),
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: 0.70),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: Colors.white.withValues(alpha: 0.10)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            buildOption(_PlayerView.song, 'Song'),
            buildOption(_PlayerView.lyrics, 'Lyrics'),
          ],
        ),
      ),
    );
  }

  Widget _buildKaraokeToggle(ThemeData theme) {
    final track = widget.playerState.currentTrack;
    if (track == null) return const SizedBox.shrink();
    final hasKaraoke =
        track.hasKaraoke ||
        (track.karaokeAudioUrl != null &&
            track.karaokeAudioUrl!.trim().isNotEmpty);
    final isKaraoke = widget.playerState.isKaraokeMode && hasKaraoke;
    return Opacity(
      opacity: hasKaraoke ? 1 : 0.45,
      child: OutlinedButton.icon(
        onPressed: hasKaraoke ? widget.onToggleKaraokeMode : null,
        icon: LucideMicVocalIcon(
          color: isKaraoke ? Colors.white : theme.colorScheme.onSurface,
        ),
        label: const Text('Karaoke'),
        style: OutlinedButton.styleFrom(
          backgroundColor: isKaraoke ? Colors.red : Colors.transparent,
          foregroundColor: isKaraoke
              ? Colors.white
              : theme.colorScheme.onSurface,
          side: BorderSide(
            color: isKaraoke
                ? Colors.red
                : theme.colorScheme.onSurface.withValues(alpha: 0.22),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(24),
          ),
          textStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
        ),
      ),
    );
  }

  Widget _buildCoverFallback(ThemeData theme) {
    return Container(
      color: Colors.black,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            Icons.music_note,
            size: 64,
            color: theme.colorScheme.primary.withValues(alpha: 0.8),
          ),
          const SizedBox(height: 10),
          Text(
            'RvWANG MELODIES',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.bold,
              letterSpacing: 2,
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLyricsView(
    ThemeData theme,
    _ParsedLyrics parsedLyrics,
    int currentPosMs,
  ) {
    final parsedLines = parsedLyrics.lines;
    if (parsedLines.isEmpty) {
      return Container(
        color: Colors.black,
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(horizontal: 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.lyrics_outlined,
              size: 38,
              color: theme.colorScheme.primary.withValues(alpha: 0.7),
            ),
            const SizedBox(height: 12),
            Text(
              "Lyrics are not available for this song.",
              textAlign: TextAlign.center,
              style: TextStyle(
                color: Colors.white.withValues(alpha: 0.68),
                fontStyle: FontStyle.italic,
              ),
            ),
          ],
        ),
      );
    }

    _ensureLyricKeys(parsedLines);
    final activeIndex = parsedLyrics.isTimed
        ? _currentLyricIndex(parsedLines, currentPosMs)
        : -1;
    if (parsedLyrics.isTimed) {
      _scrollToActiveLyric(activeIndex);
    }

    return Container(
      color: Colors.black,
      child: ScrollbarTheme(
        data: ScrollbarThemeData(
          thickness: const WidgetStatePropertyAll(2),
          thumbColor: WidgetStatePropertyAll(
            Colors.white.withValues(alpha: 0.35),
          ),
        ),
        child: Scrollbar(
          controller: _lyricsScrollController,
          child: SingleChildScrollView(
            controller: _lyricsScrollController,
            padding: const EdgeInsets.fromLTRB(20, 30, 20, 30),
            child: Column(
              children: [
                for (int i = 0; i < parsedLines.length; i++)
                  _buildLyricLine(
                    theme: theme,
                    parsedLines: parsedLines,
                    index: i,
                    activeIndex: activeIndex,
                    isPlain: !parsedLyrics.isTimed,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildLyricLine({
    required ThemeData theme,
    required List<_LyricLine> parsedLines,
    required int index,
    required int activeIndex,
    required bool isPlain,
  }) {
    final line = parsedLines[index];
    final isActive = index == activeIndex;
    final isTitle = index == 0;
    final isIndicator = _isLyricIndicator(line.text);
    final TextStyle style;
    if (isTitle || isIndicator) {
      style = TextStyle(
        fontSize: isTitle ? 17 : 13,
        height: 1.5,
        fontWeight: isTitle ? FontWeight.w800 : FontWeight.w700,
        letterSpacing: isTitle ? 0.3 : 1.1,
        color: theme.colorScheme.primary,
      );
    } else if (isActive) {
      style = TextStyle(
        fontSize: 18,
        height: 1.45,
        fontWeight: FontWeight.w800,
        color: Colors.white,
      );
    } else {
      style = TextStyle(
        fontSize: 15,
        height: 1.5,
        fontWeight: FontWeight.w500,
        color: Colors.white.withValues(alpha: isPlain ? 0.85 : 0.58),
      );
    }

    return Padding(
      key: _lyricKeys[index],
      padding: EdgeInsets.symmetric(vertical: isActive ? 8 : 5),
      child: AnimatedDefaultTextStyle(
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOut,
        style: style,
        textAlign: TextAlign.center,
        child: Text(line.text),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final track = widget.playerState.currentTrack;
    if (track == null) return const SizedBox.shrink();

    final theme = Theme.of(context);
    final parsedLyrics = _parseLyrics(track.lyrics);
    final bool isKaraoke = widget.playerState.isKaraokeMode;
    final Color accent = isKaraoke ? Colors.red : theme.colorScheme.primary;

    return Container(
      color: theme.colorScheme.surface,
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
      child: Column(
        children: [
          SizedBox(height: 16),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              IconButton(
                icon: const Icon(Icons.keyboard_arrow_down),
                onPressed: widget.onDismiss,
              ),
              Column(
                children: [
                  Text(
                    "PLAYING NOW",
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.bold,
                      color: theme.colorScheme.primary,
                      letterSpacing: 1,
                    ),
                  ),
                  Text(
                    track.albumName,
                    style: TextStyle(
                      fontSize: 10.7,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
              if (track.lyrics.trim().isNotEmpty)
                IconButton(
                  icon: _exportingPdf
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.picture_as_pdf_outlined),
                  tooltip: 'Export lyrics PDF',
                  onPressed: _exportingPdf ? null : _exportLyricsPdf,
                )
              else
                const SizedBox(width: 48),
            ],
          ),
          const SizedBox(height: 8),
          _buildViewSwitch(),
          const SizedBox(height: 8),

          Expanded(
            child: SingleChildScrollView(
              child: Column(
                children: [
                  const SizedBox(height: 16),
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final coverImages = widget.albumCoverImages
                          .where((path) => path.trim().isNotEmpty)
                          .toList();
                      final int coverIndex = coverImages.isEmpty
                          ? 0
                          : _coverIndex % coverImages.length;

                      final double coverSize = _coverSizeFor(constraints);

                      return Container(
                        width: coverSize,
                        height: coverSize,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(24),
                          border: Border.all(
                            color: theme.colorScheme.outlineVariant.withValues(
                              alpha: 0.35,
                            ),
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.55),
                              blurRadius: 50,
                              offset: const Offset(0, 20),
                            ),
                          ],
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(23),
                          child: _activeView == _PlayerView.lyrics
                              ? _buildLyricsView(
                                  theme,
                                  parsedLyrics,
                                  widget.playerState.currentPositionMs,
                                )
                              : Stack(
                                  fit: StackFit.expand,
                                  children: [
                                    if (coverImages.isEmpty)
                                      _buildCoverFallback(theme)
                                    else
                                      NotificationListener<ScrollNotification>(
                                        onNotification: (notification) {
                                          if (notification
                                                  is ScrollStartNotification &&
                                              notification.dragDetails !=
                                                  null) {
                                            _coverTimer?.cancel();
                                          } else if (notification
                                              is ScrollEndNotification) {
                                            _startCoverTimer();
                                          }
                                          return false;
                                        },
                                        child: PageView.builder(
                                          controller: _coverPageController,
                                          physics: coverImages.length > 1
                                              ? const PageScrollPhysics()
                                              : const NeverScrollableScrollPhysics(),
                                          onPageChanged: (page) {
                                            final nextIndex =
                                                page % coverImages.length;
                                            if (nextIndex == _coverIndex) {
                                              return;
                                            }
                                            setState(
                                              () => _coverIndex = nextIndex,
                                            );
                                          },
                                          itemBuilder: (context, page) {
                                            final path =
                                                coverImages[page %
                                                    coverImages.length];
                                            final imageUrl =
                                                ApiService.resolveMediaUrl(
                                                  path,
                                                );
                                            if (imageUrl.isEmpty) {
                                              return _buildCoverFallback(theme);
                                            }
                                            return CachedNetworkImage(
                                              imageUrl: imageUrl,
                                              width: coverSize,
                                              height: coverSize,
                                              fit: BoxFit.cover,
                                              placeholder: (context, url) =>
                                                  Container(
                                                    color: theme
                                                        .colorScheme
                                                        .surfaceContainerHighest,
                                                    child: const Center(
                                                      child:
                                                          CircularProgressIndicator(
                                                            strokeWidth: 2,
                                                          ),
                                                    ),
                                                  ),
                                              errorWidget:
                                                  (context, url, error) =>
                                                      SizedBox.expand(
                                                        child:
                                                            _buildCoverFallback(
                                                              theme,
                                                            ),
                                                      ),
                                            );
                                          },
                                        ),
                                      ),
                                    if (coverImages.length > 1) ...[
                                      Positioned(
                                        left: 0,
                                        right: 0,
                                        bottom: 14,
                                        child: Row(
                                          mainAxisAlignment:
                                              MainAxisAlignment.center,
                                          children: List.generate(
                                            coverImages.length,
                                            (index) {
                                              final isActive =
                                                  index == coverIndex;
                                              return AnimatedContainer(
                                                duration: const Duration(
                                                  milliseconds: 250,
                                                ),
                                                margin:
                                                    const EdgeInsets.symmetric(
                                                      horizontal: 3,
                                                    ),
                                                width: isActive ? 16 : 6,
                                                height: 6,
                                                decoration: BoxDecoration(
                                                  color: isActive
                                                      ? Colors.white
                                                      : Colors.white.withValues(
                                                          alpha: 0.45,
                                                        ),
                                                  borderRadius:
                                                      BorderRadius.circular(3),
                                                  boxShadow: [
                                                    BoxShadow(
                                                      color: Colors.black
                                                          .withValues(
                                                            alpha: 0.3,
                                                          ),
                                                      blurRadius: 3,
                                                    ),
                                                  ],
                                                ),
                                              );
                                            },
                                          ),
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                        ),
                      );
                    },
                  ),

                  const SizedBox(height: 20),

                  LayoutBuilder(
                    builder: (context, constraints) {
                      final double infoWidth = _coverSizeFor(constraints);
                      return SizedBox(
                        width: infoWidth,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text(
                              track.title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 20,
                                fontWeight: FontWeight.bold,
                                color: theme.colorScheme.onSurface,
                              ),
                              textAlign: TextAlign.left,
                            ),
                            const SizedBox(height: 3),
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.center,
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        "Yo   - ${track.artistName}",
                                        maxLines: 2,
                                        softWrap: true,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 14,
                                          color: theme
                                              .colorScheme
                                              .onPrimaryContainer,
                                        ),
                                        textAlign: TextAlign.left,
                                      ),
                                      if (track.composerName.trim().isNotEmpty)
                                        Text(
                                          "Mv́n - ${track.composerName}",
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 12,
                                            color: theme
                                                .colorScheme
                                                .onSurfaceVariant,
                                          ),
                                          textAlign: TextAlign.left,
                                        ),
                                      // if (track.composerName.trim().isNotEmpty)
                                      //   Padding(
                                      //     padding: const EdgeInsets.only(top: 2),
                                      //     child: Text(
                                      //       'Composer: ${track.composerName}',
                                      //       maxLines: 1,
                                      //       overflow: TextOverflow.ellipsis,
                                      //       style: TextStyle(
                                      //         fontSize: 12,
                                      //         fontStyle: FontStyle.italic,
                                      //         color: theme.colorScheme.onSurfaceVariant
                                      //             .withValues(alpha: 0.75),
                                      //       ),
                                      //       textAlign: TextAlign.left,
                                      //     ),
                                      //   ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 12),
                                _buildKaraokeToggle(theme),
                              ],
                            ),

                            const SizedBox(height: 5),
                            SliderTheme(
                              data: SliderTheme.of(context).copyWith(
                                thumbColor: accent,
                                activeTrackColor: accent,
                                inactiveTrackColor: theme
                                    .colorScheme
                                    .onSurfaceVariant
                                    .withValues(alpha: 0.32),
                                trackHeight: 4,
                              ),
                              child: Slider(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 14,
                                ),
                                value: widget.playerState.currentPositionSec
                                    .toDouble(),
                                min: 0,
                                max: widget.playerState.durationSec > 0
                                    ? widget.playerState.durationSec.toDouble()
                                    : 1,
                                onChanged: (val) =>
                                    widget.onSeekTo(val.toInt()),
                              ),
                            ),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  _formatDuration(
                                    widget.playerState.currentPositionSec,
                                  ),
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: theme.colorScheme.onSurfaceVariant,
                                  ),
                                ),
                                Text(
                                  _formatDuration(
                                    widget.playerState.durationSec,
                                  ),
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: theme.colorScheme.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      );
                    },
                  ),

                  const SizedBox(height: 16),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      IconButton(
                        icon: Icon(Icons.shuffle),
                        color: widget.playerState.isShuffle
                            ? theme.colorScheme.primary
                            : theme.colorScheme.onSurfaceVariant,
                        onPressed: widget.onToggleShuffle,
                      ),
                      IconButton(
                        icon: const Icon(Icons.skip_previous, size: 32),
                        color: theme.colorScheme.onSurface,
                        onPressed: widget.onPrevious,
                      ),
                      IconButton(
                        icon: const Icon(Icons.replay_10),
                        color: theme.colorScheme.onSurfaceVariant,
                        onPressed: () => widget.onSeekRelative(-10),
                      ),
                      GestureDetector(
                        onTap: widget.onTogglePlayPause,
                        child: Container(
                          width: 64,
                          height: 64,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: accent,
                          ),
                          child: Icon(
                            widget.playerState.isPlaying
                                ? Icons.pause
                                : Icons.play_arrow,
                            size: 36,
                            color: theme.colorScheme.onPrimary,
                          ),
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.forward_10),
                        color: theme.colorScheme.onSurfaceVariant,
                        onPressed: () => widget.onSeekRelative(10),
                      ),
                      IconButton(
                        icon: const Icon(Icons.skip_next, size: 32),
                        color: theme.colorScheme.onSurface,
                        onPressed: widget.onNext,
                      ),
                      IconButton(
                        icon: Icon(
                          widget.playerState.isLooping
                              ? Icons.repeat_one
                              : Icons.repeat,
                        ),
                        color: widget.playerState.isLooping
                            ? theme.colorScheme.primary
                            : theme.colorScheme.onSurfaceVariant,
                        onPressed: widget.onToggleLoop,
                      ),
                    ],
                  ),

                  const SizedBox(height: 24),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
