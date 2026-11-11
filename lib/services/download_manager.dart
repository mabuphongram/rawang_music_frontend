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

  static const int maxDownloadedSongs = 20;
  static const int _maxDownloadBytes = 500 * 1024 * 1024;
  static const String _indexFileName = 'downloads_index.json';

  final Map<String, String> _files = {};
  final Map<String, Future<bool>> _inFlight = {};

  Directory? _dir;
  bool _initialized = false;
  Future<void>? _initFuture;
  Future<void> _writeQueue = Future.value();

  bool get isInitialized => _initialized;

  int get downloadedCount => _files.length;

  Set<String> get downloadedTrackIds => Set.unmodifiable(_files.keys);

  bool hasDownloaded(String trackId) => _files.containsKey(trackId);

  Future<void> initialize() {
    if (_initialized) return Future.value();
    return _initFuture ??= _initialize().whenComplete(() {
      if (!_initialized) _initFuture = null;
    });
  }

  Future<String?> localPathFor(String trackId) async {
    await initialize();
    final fileName = _files[trackId];
    if (fileName == null) return null;

    final file = File(_pathFor(fileName));
    try {
      if (await file.exists() && await file.length() > 0) {
        return file.path;
      }
    } catch (e) {
      debugPrint('Downloaded audio check failed for $trackId: $e');
    }

    _files.remove(trackId);
    await _saveIndex();
    return null;
  }

  Future<bool> download({required String trackId, required String remoteUrl}) {
    final existing = _inFlight[trackId];
    if (existing != null) return existing;

    final future = _downloadInternal(trackId: trackId, remoteUrl: remoteUrl)
        .whenComplete(() {
          _inFlight.remove(trackId);
        });
    _inFlight[trackId] = future;
    return future;
  }

  Future<void> remove(String trackId) async {
    await initialize();
    final fileName = _files.remove(trackId);
    if (fileName != null) {
      await _deleteFile(fileName);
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
  }) async {
    await initialize();
    final dir = _dir;
    if (dir == null) return false;

    final existingPath = await localPathFor(trackId);
    if (existingPath != null) return true;

    final cacheKey = '$trackId|original';
    String? cachedPath;
    try {
      cachedPath = await AudioCacheManager.instance.takeCachedFileForDownload(
        cacheKey: cacheKey,
        remoteUrl: remoteUrl,
      );
    } catch (e) {
      debugPrint('Cache handoff lookup failed for $trackId: $e');
    }

    final fileName =
        'dl_${_safeKey(trackId)}.${audioFileExtensionFor(remoteUrl)}';
    final tempPath = '${dir.path}${Platform.pathSeparator}$fileName.part';
    final targetPath = '${dir.path}${Platform.pathSeparator}$fileName';
    try {
      if (cachedPath != null) {
        try {
          await _deletePath(targetPath);
          await File(cachedPath).copy(targetPath);
          await AudioCacheManager.instance.remove(cacheKey);

          final previous = _files[trackId];
          if (previous != null && previous != fileName) {
            await _deleteFile(previous);
          }

          _files[trackId] = fileName;
          await _saveIndex();
          return true;
        } catch (e) {
          debugPrint('Cache handoff failed for $trackId: $e');
        }
      }

      await _deletePath(tempPath);
      final writtenBytes = await downloadAudioFileInBackground(
        url: remoteUrl,
        tempPath: tempPath,
        userAgent: AuthService.appUserAgent,
        maxBytes: _maxDownloadBytes,
      );
      if (writtenBytes <= 0) return false;

      await _deletePath(targetPath);
      await File(tempPath).rename(targetPath);

      final previous = _files[trackId];
      if (previous != null && previous != fileName) {
        await _deleteFile(previous);
      }

      _files[trackId] = fileName;
      await _saveIndex();
      return true;
    } catch (e) {
      debugPrint('Audio download failed for $trackId: $e');
      return false;
    } finally {
      AudioCacheManager.instance.releaseCacheDownload(cacheKey);
      await _deletePath(tempPath);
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
      if (files is! Map) return;

      for (final item in files.entries) {
        if (item.key is! String ||
            item.value is! String ||
            (item.value as String).isEmpty) {
          continue;
        }
        _files[item.key as String] = item.value as String;
      }
    } catch (e) {
      debugPrint('Download index read failed: $e');
    }
  }

  Future<void> _removeOrphans() async {
    final dir = _dir;
    if (dir == null) return;

    final knownFiles = _files.values.toSet();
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
    final missingKeys = <String>[];
    for (final entry in _files.entries) {
      final file = File(_pathFor(entry.value));
      try {
        if (!await file.exists() || await file.length() == 0) {
          missingKeys.add(entry.key);
        }
      } catch (_) {
        missingKeys.add(entry.key);
      }
    }
    if (missingKeys.isEmpty) return;

    for (final key in missingKeys) {
      _files.remove(key);
    }
    await _saveIndex();
  }

  Future<void> _saveIndex() {
    final dir = _dir;
    if (dir == null) return Future.value();

    _writeQueue = _writeQueue.then((_) async {
      try {
        final payload = jsonEncode({
          'version': 1,
          'files': Map<String, String>.from(_files),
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

  String _baseName(String path) => path.split(Platform.pathSeparator).last;

  String _safeKey(String key) {
    return base64Url.encode(utf8.encode(key)).replaceAll('=', '');
  }
}
