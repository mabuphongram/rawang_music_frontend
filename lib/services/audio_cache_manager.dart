import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:rawang_melodies/data/remote/auth_service.dart';
import 'package:rawang_melodies/services/audio_file_downloader.dart';

class AudioCacheSource {
  final String path;
  final bool isLocal;

  const AudioCacheSource(this.path, {required this.isLocal});
}

class _CacheEntry {
  _CacheEntry({
    required this.key,
    required this.fileName,
    required this.url,
    required this.sizeBytes,
    required this.lastPlayedAtMs,
  });

  final String key;
  final String fileName;
  final String url;
  final int sizeBytes;
  int lastPlayedAtMs;

  Map<String, dynamic> toJson() => {
    'file': fileName,
    'url': url,
    'size': sizeBytes,
    'lastPlayed': lastPlayedAtMs,
  };

  factory _CacheEntry.fromJson(String key, Map<String, dynamic> json) {
    return _CacheEntry(
      key: key,
      fileName: json['file'] as String? ?? '',
      url: json['url'] as String? ?? '',
      sizeBytes: (json['size'] as num?)?.toInt() ?? 0,
      lastPlayedAtMs: (json['lastPlayed'] as num?)?.toInt() ?? 0,
    );
  }
}

class AudioCacheManager {
  AudioCacheManager._();

  static final AudioCacheManager instance = AudioCacheManager._();

  static const int maxCacheBytes = 500 * 1024 * 1024;
  static const String _indexFileName = 'audio_cache_index.json';

  final Map<String, _CacheEntry> _entries = {};
  final Set<String> _suppressedCacheKeys = {};

  Directory? _cacheDir;
  String? _activeKey;
  String? _activeDownloadKey;
  Completer<void>? _activeDownloadCompleter;
  String? _pendingDownloadKey;
  String? _pendingDownloadUrl;
  String? _scheduledKey;
  Timer? _downloadTimer;
  bool _initialized = false;
  Future<void>? _initFuture;
  Future<void> _writeQueue = Future.value();

  Future<void> initialize() {
    if (_initialized) return Future.value();
    return _initFuture ??= _initialize();
  }

  Future<AudioCacheSource> sourceFor({
    required String cacheKey,
    required String remoteUrl,
  }) async {
    if (!remoteUrl.startsWith('http://') && !remoteUrl.startsWith('https://')) {
      return AudioCacheSource(remoteUrl, isLocal: false);
    }

    await initialize();
    _cancelScheduledDownload();
    _activeKey = cacheKey;

    final dir = _cacheDir;
    if (dir == null) {
      return AudioCacheSource(remoteUrl, isLocal: false);
    }

    final entry = _entries[cacheKey];
    if (entry != null) {
      if (entry.url != remoteUrl) {
        await remove(cacheKey);
      } else {
        final file = File(_pathFor(entry.fileName));
        if (await file.exists() && await file.length() > 0) {
          entry.lastPlayedAtMs = DateTime.now().millisecondsSinceEpoch;
          unawaited(_saveIndex());
          return AudioCacheSource(file.path, isLocal: true);
        }
        await remove(cacheKey);
      }
    }

    _scheduleDownload(cacheKey, remoteUrl);
    return AudioCacheSource(remoteUrl, isLocal: false);
  }

  Future<void> remove(String cacheKey) async {
    final entry = _entries.remove(cacheKey);
    if (entry == null) return;
    await _deleteFile(entry.fileName);
    await _saveIndex();
  }

  Future<String?> takeCachedFileForDownload({
    required String cacheKey,
    required String remoteUrl,
  }) async {
    _suppressedCacheKeys.add(cacheKey);
    if (_scheduledKey == cacheKey) {
      _cancelScheduledDownload();
    }
    if (_pendingDownloadKey == cacheKey) {
      _pendingDownloadKey = null;
      _pendingDownloadUrl = null;
    }

    await initialize();
    final dir = _cacheDir;
    if (dir == null) return null;

    if (_activeDownloadKey == cacheKey) {
      final completer = _activeDownloadCompleter;
      if (completer != null) {
        await completer.future;
      }
    }

    final entry = _entries[cacheKey];
    if (entry != null) {
      if (entry.url != remoteUrl) {
        await remove(cacheKey);
      } else {
        final file = File(_pathFor(entry.fileName));
        if (await file.exists() && await file.length() > 0) {
          entry.lastPlayedAtMs = DateTime.now().millisecondsSinceEpoch;
          unawaited(_saveIndex());
          return file.path;
        }
        await remove(cacheKey);
      }
    }

    return null;
  }

  void releaseCacheDownload(String cacheKey) {
    _suppressedCacheKeys.remove(cacheKey);
  }

  void markInactive() {
    _activeKey = null;
    _pendingDownloadKey = null;
    _pendingDownloadUrl = null;
    _cancelScheduledDownload();
  }

  Future<void> _initialize() async {
    try {
      Directory baseDir;
      try {
        baseDir = await getApplicationCacheDirectory();
      } catch (_) {
        baseDir = await getTemporaryDirectory();
      }

      final dir = Directory(
        '${baseDir.path}${Platform.pathSeparator}rawang_audio_cache',
      );
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }
      _cacheDir = dir;

      await _loadIndex();
      await _removeOrphans();
      await _removeMissingFiles();
      await _evictIfNeeded();
    } catch (e) {
      debugPrint('Audio cache initialization failed: $e');
    } finally {
      _initialized = true;
    }
  }

  Future<void> _loadIndex() async {
    final file = File(_indexPath);
    if (!await file.exists()) return;

    try {
      final raw = await file.readAsString();
      if (raw.trim().isEmpty) return;
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return;
      final entries = decoded['entries'];
      if (entries is! Map) return;

      for (final item in entries.entries) {
        if (item.key is! String || item.value is! Map) continue;
        final entry = _CacheEntry.fromJson(
          item.key as String,
          Map<String, dynamic>.from(item.value as Map),
        );
        if (entry.fileName.isEmpty || entry.url.isEmpty) continue;
        _entries[entry.key] = entry;
      }
    } catch (e) {
      debugPrint('Audio cache index read failed: $e');
    }
  }

  Future<void> _removeOrphans() async {
    final dir = _cacheDir;
    if (dir == null) return;

    final knownFiles = _entries.values.map((e) => e.fileName).toSet();
    try {
      await for (final entity in dir.list()) {
        if (entity is! File) continue;
        final fileName = _baseName(entity.path);
        if (fileName == _indexFileName || knownFiles.contains(fileName)) {
          continue;
        }
        await _deletePath(entity.path);
      }
    } catch (e) {
      debugPrint('Audio cache orphan cleanup failed: $e');
    }
  }

  Future<void> _removeMissingFiles() async {
    final invalidKeys = <String>[];
    for (final entry in _entries.values) {
      final file = File(_pathFor(entry.fileName));
      if (!await file.exists() || await file.length() == 0) {
        invalidKeys.add(entry.key);
      }
    }
    if (invalidKeys.isEmpty) return;

    for (final key in invalidKeys) {
      _entries.remove(key);
    }
    await _saveIndex();
  }

  void _cancelScheduledDownload() {
    _downloadTimer?.cancel();
    _downloadTimer = null;
    _scheduledKey = null;
  }

  void _scheduleDownload(String cacheKey, String remoteUrl) {
    if (_suppressedCacheKeys.contains(cacheKey)) return;
    if (_scheduledKey == cacheKey && (_downloadTimer?.isActive ?? false)) {
      return;
    }
    _cancelScheduledDownload();
    _scheduledKey = cacheKey;
    _downloadTimer = Timer(const Duration(seconds: 2), () {
      _downloadTimer = null;
      _scheduledKey = null;
      if (_activeKey != cacheKey) return;
      _startDownload(cacheKey, remoteUrl);
    });
  }

  void _startDownload(String cacheKey, String remoteUrl) {
    if (_suppressedCacheKeys.contains(cacheKey)) return;
    if (_activeDownloadKey == cacheKey) return;
    if (_activeDownloadKey != null) {
      _pendingDownloadKey = cacheKey;
      _pendingDownloadUrl = remoteUrl;
      return;
    }
    _activeDownloadKey = cacheKey;
    _activeDownloadCompleter = Completer<void>();
    unawaited(_download(cacheKey, remoteUrl));
  }

  Future<void> _download(String cacheKey, String remoteUrl) async {
    final dir = _cacheDir;
    if (dir == null) {
      _finishActiveDownload(cacheKey);
      return;
    }

    final fileName =
        'ac_${_safeKey(cacheKey)}.${audioFileExtensionFor(remoteUrl)}';
    final tempPath = '${dir.path}${Platform.pathSeparator}$fileName.part';
    try {
      await _deletePath(tempPath);
      final writtenBytes = await downloadAudioFileInBackground(
        url: remoteUrl,
        tempPath: tempPath,
        userAgent: AuthService.appUserAgent,
        maxBytes: maxCacheBytes,
      );

      final file = File('${dir.path}${Platform.pathSeparator}$fileName');
      await _deletePath(file.path);
      await File(tempPath).rename(file.path);

      final previous = _entries[cacheKey];
      if (previous != null && previous.fileName != fileName) {
        await _deleteFile(previous.fileName);
      }

      _entries[cacheKey] = _CacheEntry(
        key: cacheKey,
        fileName: fileName,
        url: remoteUrl,
        sizeBytes: writtenBytes,
        lastPlayedAtMs: DateTime.now().millisecondsSinceEpoch,
      );
      await _saveIndex();
      await _evictIfNeeded();
    } catch (e) {
      debugPrint('Audio cache download failed for $cacheKey: $e');
    } finally {
      _finishActiveDownload(cacheKey);
      await _deletePath(tempPath);
      _startPendingDownloadIfNeeded();
    }
  }

  void _finishActiveDownload(String cacheKey) {
    if (_activeDownloadKey != cacheKey) return;
    _activeDownloadKey = null;
    final completer = _activeDownloadCompleter;
    _activeDownloadCompleter = null;
    if (completer != null && !completer.isCompleted) {
      completer.complete();
    }
  }

  void _startPendingDownloadIfNeeded() {
    final key = _pendingDownloadKey;
    final url = _pendingDownloadUrl;
    _pendingDownloadKey = null;
    _pendingDownloadUrl = null;
    if (key == null || url == null || _activeKey != key) return;
    _startDownload(key, url);
  }

  Future<void> _evictIfNeeded() async {
    var totalBytes = _entries.values.fold<int>(
      0,
      (sum, entry) => sum + entry.sizeBytes,
    );
    if (totalBytes <= maxCacheBytes) return;

    final candidates =
        _entries.values.where((entry) => entry.key != _activeKey).toList()
          ..sort((a, b) => a.lastPlayedAtMs.compareTo(b.lastPlayedAtMs));

    for (final entry in candidates) {
      if (totalBytes <= maxCacheBytes) break;
      _entries.remove(entry.key);
      totalBytes -= entry.sizeBytes;
      await _deleteFile(entry.fileName);
    }

    await _saveIndex();
  }

  Future<void> _saveIndex() {
    final dir = _cacheDir;
    if (dir == null) return Future.value();

    _writeQueue = _writeQueue.then((_) async {
      try {
        final payload = jsonEncode({
          'version': 1,
          'entries': {
            for (final entry in _entries.entries)
              entry.key: entry.value.toJson(),
          },
        });
        final tempFile = File('$_indexPath.tmp');
        await tempFile.writeAsString(payload, flush: true);
        final file = File(_indexPath);
        if (await file.exists()) {
          await file.delete();
        }
        await tempFile.rename(file.path);
      } catch (e) {
        debugPrint('Audio cache index write failed: $e');
      }
    });
    return _writeQueue;
  }

  Future<void> _deleteFile(String fileName) async {
    final dir = _cacheDir;
    if (dir == null || fileName.isEmpty) return;
    await _deletePath('${dir.path}${Platform.pathSeparator}$fileName');
  }

  Future<void> _deletePath(String path) async {
    try {
      final file = File(path);
      if (await file.exists()) {
        await file.delete();
      }
    } catch (e) {
      debugPrint('Audio cache delete failed: $e');
    }
  }

  String get _indexPath =>
      '${_cacheDir!.path}${Platform.pathSeparator}$_indexFileName';

  String _pathFor(String fileName) =>
      '${_cacheDir!.path}${Platform.pathSeparator}$fileName';

  String _baseName(String path) => path.split(Platform.pathSeparator).last;

  String _safeKey(String key) {
    return base64Url.encode(utf8.encode(key)).replaceAll('=', '');
  }
}
