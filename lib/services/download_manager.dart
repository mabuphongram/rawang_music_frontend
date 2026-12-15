import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:rawang_melodies/data/remote/auth_service.dart';
import 'package:rawang_melodies/services/audio_cache_manager.dart';
import 'package:rawang_melodies/services/audio_file_downloader.dart';

class DownloadManager {
  DownloadManager._();

  static final DownloadManager instance = DownloadManager._();

  static const int maxDownloadedSongs = 50;
  static const int _maxDownloadBytes = 500 * 1024 * 1024;
  static const String _indexFileName = 'downloads_index.json';

  final Map<String, String> _files = {};
  final Map<String, String> _karaokeFiles = {};
  final Map<String, Future<bool>> _inFlight = {};

  Directory? _dir;
  bool _initialized = false;
  Future<void>? _initFuture;
  Future<void> _writeQueue = Future.value();

  bool get isInitialized => _initialized;

  int get downloadedCount => _files.length;

  Set<String> get downloadedTrackIds => Set.unmodifiable(_files.keys);

  bool hasDownloaded(String trackId) => _files.containsKey(trackId);

  bool hasKaraokeDownloaded(String trackId) =>
      _karaokeFiles.containsKey(trackId);

  Future<void> initialize() {
    if (_initialized) return Future.value();
    return _initFuture ??= _initialize().whenComplete(() {
      if (!_initialized) _initFuture = null;
    });
  }

  Future<String?> localPathFor(String trackId, {bool karaoke = false}) async {
    await initialize();
    final files = karaoke ? _karaokeFiles : _files;
    final fileName = files[trackId];
    if (fileName == null) return null;

    final path = await _existingPath(fileName);
    if (path != null) return path;

    files.remove(trackId);
    await _saveIndex();
    return null;
  }

  Future<bool> download({
    required String trackId,
    required String remoteUrl,
    String? karaokeRemoteUrl,
  }) {
    final existing = _inFlight[trackId];
    if (existing != null) return existing;

    final future =
        _downloadInternal(
          trackId: trackId,
          remoteUrl: remoteUrl,
          karaokeRemoteUrl: karaokeRemoteUrl,
        ).whenComplete(() {
          _inFlight.remove(trackId);
        });
    _inFlight[trackId] = future;
    return future;
  }

  Future<void> remove(String trackId) async {
    await initialize();
    final fileName = _files.remove(trackId);
    final karaokeFileName = _karaokeFiles.remove(trackId);
    if (fileName != null) {
      await _deleteFile(fileName);
    }
    if (karaokeFileName != null) {
      await _deleteFile(karaokeFileName);
    }
    await _saveIndex();
  }

  Future<void> _initialize() async {
    try {
      Directory baseDir;
      try {
        baseDir = await getApplicationSupportDirectory();
      } catch (_) {
        baseDir = await getApplicationDocumentsDirectory();
      }

      final dir = Directory(
        '${baseDir.path}${Platform.pathSeparator}downloaded_audio',
      );
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }
      _dir = dir;

      await _loadIndex();
      await _removeOrphans();
      await _removeMissingFiles();
      _initialized = true;
    } catch (e) {
      debugPrint('Download manager initialization failed: $e');
    }
  }

  Future<bool> _downloadInternal({
    required String trackId,
    required String remoteUrl,
    String? karaokeRemoteUrl,
  }) async {
    await initialize();
    final dir = _dir;
    if (dir == null) return false;

    var needsOriginal = true;
    final existingOriginal = _files[trackId];
    if (existingOriginal != null) {
      if (await _existingPath(existingOriginal) != null) {
        needsOriginal = false;
      } else {
        _files.remove(trackId);
      }
    }

    var needsKaraoke = false;
    final existingKaraoke = _karaokeFiles[trackId];
    if (karaokeRemoteUrl == null) {
      if (existingKaraoke != null) {
        _karaokeFiles.remove(trackId);
        await _deleteFile(existingKaraoke);
      }
    } else if (existingKaraoke != null &&
        await _existingPath(existingKaraoke) != null) {
      needsKaraoke = false;
    } else {
      if (existingKaraoke != null) {
        _karaokeFiles.remove(trackId);
      }
      needsKaraoke = true;
    }

    if (!needsOriginal && !needsKaraoke) {
      await _saveIndex();
      return true;
    }

    final safeKey = _safeKey(trackId);
    final originalFileName = 'dl_$safeKey.${audioFileExtensionFor(remoteUrl)}';
    final karaokeFileName = karaokeRemoteUrl == null
        ? null
        : 'dl_${safeKey}_karaoke.${audioFileExtensionFor(karaokeRemoteUrl)}';

    var committedOriginal = !needsOriginal;
    var committedKaraoke = !needsKaraoke;

    try {
      if (needsOriginal) {
        final staged = await _stageFile(
          cacheKey: '$trackId|original',
          remoteUrl: remoteUrl,
          targetPath: _pathFor(originalFileName),
        );
        if (!staged) return false;
      }

      if (needsKaraoke) {
        final staged = await _stageFile(
          cacheKey: '$trackId|karaoke',
          remoteUrl: karaokeRemoteUrl!,
          targetPath: _pathFor(karaokeFileName!),
        );
        if (!staged) return false;
      }

      if (needsOriginal) {
        final targetPath = _pathFor(originalFileName);
        final previous = _files[trackId];
        await _deletePath(targetPath);
        await File('$targetPath.part').rename(targetPath);
        if (previous != null && previous != originalFileName) {
          await _deleteFile(previous);
        }
        _files[trackId] = originalFileName;
        committedOriginal = true;
      }

      if (needsKaraoke) {
        final targetPath = _pathFor(karaokeFileName!);
        final previous = _karaokeFiles[trackId];
        await _deletePath(targetPath);
        await File('$targetPath.part').rename(targetPath);
        if (previous != null && previous != karaokeFileName) {
          await _deleteFile(previous);
        }
        _karaokeFiles[trackId] = karaokeFileName;
        committedKaraoke = true;
      }

      await _saveIndex();
      return true;
    } catch (e) {
      debugPrint('Audio download failed for $trackId: $e');
      return false;
    } finally {
      if (!committedOriginal) {
        await _deletePath('${_pathFor(originalFileName)}.part');
      }
      if (karaokeFileName != null && !committedKaraoke) {
        await _deletePath('${_pathFor(karaokeFileName)}.part');
      }
    }
  }

  Future<bool> _stageFile({
    required String cacheKey,
    required String remoteUrl,
    required String targetPath,
  }) async {
    final stagePath = '$targetPath.part';
    String? cachedPath;
    try {
      cachedPath = await AudioCacheManager.instance.takeCachedFileForDownload(
        cacheKey: cacheKey,
        remoteUrl: remoteUrl,
      );
    } catch (e) {
      debugPrint('Cache handoff lookup failed for $cacheKey: $e');
    }

    try {
      if (cachedPath != null) {
        try {
          await _deletePath(stagePath);
          await File(cachedPath).copy(stagePath);
          await AudioCacheManager.instance.remove(cacheKey);
          return true;
        } catch (e) {
          debugPrint('Cache handoff failed for $cacheKey: $e');
        }
      }

      await _deletePath(stagePath);
      final writtenBytes = await downloadAudioFileInBackground(
        url: remoteUrl,
        tempPath: stagePath,
        userAgent: AuthService.appUserAgent,
        maxBytes: _maxDownloadBytes,
      );
      return writtenBytes > 0;
    } catch (e) {
      debugPrint('Audio download failed for $cacheKey: $e');
      return false;
    } finally {
      AudioCacheManager.instance.releaseCacheDownload(cacheKey);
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

      final files = decoded['files'];
      if (files is Map) {
        for (final item in files.entries) {
          if (item.key is! String) continue;
          final key = item.key as String;
          final value = item.value;
          if (value is String && value.isNotEmpty) {
            _files[key] = value;
          } else if (value is Map) {
            final original = value['original'];
            final karaoke = value['karaoke'];
            if (original is String && original.isNotEmpty) {
              _files[key] = original;
            }
            if (karaoke is String && karaoke.isNotEmpty) {
              _karaokeFiles[key] = karaoke;
            }
          }
        }
      }

      final karaokeFiles = decoded['karaokeFiles'];
      if (karaokeFiles is Map) {
        for (final item in karaokeFiles.entries) {
          if (item.key is! String ||
              item.value is! String ||
              (item.value as String).isEmpty) {
            continue;
          }
          _karaokeFiles[item.key as String] = item.value as String;
        }
      }
    } catch (e) {
      debugPrint('Download index read failed: $e');
    }
  }

  Future<void> _removeOrphans() async {
    final dir = _dir;
    if (dir == null) return;

    final knownFiles = <String>{..._files.values, ..._karaokeFiles.values};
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
      debugPrint('Download orphan cleanup failed: $e');
    }
  }

  Future<void> _removeMissingFiles() async {
    final missingTracks = <String>[];
    for (final entry in _files.entries) {
      if (await _existingPath(entry.value) == null) {
        missingTracks.add(entry.key);
      }
    }

    for (final key in missingTracks) {
      _files.remove(key);
      final karaokeFileName = _karaokeFiles.remove(key);
      if (karaokeFileName != null) {
        await _deleteFile(karaokeFileName);
      }
    }

    final missingKaraoke = <String>[];
    for (final entry in _karaokeFiles.entries) {
      if (await _existingPath(entry.value) == null) {
        missingKaraoke.add(entry.key);
      }
    }

    for (final key in missingKaraoke) {
      _karaokeFiles.remove(key);
    }

    if (missingTracks.isEmpty && missingKaraoke.isEmpty) return;
    await _saveIndex();
  }

  Future<void> _saveIndex() {
    final dir = _dir;
    if (dir == null) return Future.value();

    _writeQueue = _writeQueue.then((_) async {
      try {
        final payload = jsonEncode({
          'version': 2,
          'files': Map<String, String>.from(_files),
          'karaokeFiles': Map<String, String>.from(_karaokeFiles),
        });
        final tempFile = File('$_indexPath.tmp');
        await tempFile.writeAsString(payload, flush: true);
        final file = File(_indexPath);
        try {
          await tempFile.rename(file.path);
        } on FileSystemException {
          if (await file.exists()) {
            await file.delete();
          }
          await tempFile.rename(file.path);
        }
      } catch (e) {
        debugPrint('Download index write failed: $e');
      }
    });
    return _writeQueue;
  }

  Future<void> _deleteFile(String fileName) async {
    final dir = _dir;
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
      debugPrint('Download delete failed: $e');
    }
  }

  String get _indexPath =>
      '${_dir!.path}${Platform.pathSeparator}$_indexFileName';

  String _pathFor(String fileName) =>
      '${_dir!.path}${Platform.pathSeparator}$fileName';

  Future<String?> _existingPath(String fileName) async {
    if (fileName.isEmpty) return null;
    final file = File(_pathFor(fileName));
    try {
      if (await file.exists() && await file.length() > 0) {
        return file.path;
      }
    } catch (e) {
      debugPrint('Downloaded audio check failed for $fileName: $e');
    }
    return null;
  }

  String _baseName(String path) => path.split(Platform.pathSeparator).last;

  String _safeKey(String key) {
    return base64Url.encode(utf8.encode(key)).replaceAll('=', '');
  }
}
