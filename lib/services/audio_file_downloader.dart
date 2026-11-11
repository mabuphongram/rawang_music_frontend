import 'dart:io';
import 'dart:isolate';

Future<int> downloadAudioFileInBackground({
  required String url,
  required String tempPath,
  required String userAgent,
  required int maxBytes,
}) {
  return Isolate.run(
    () => _downloadAudioFile(
      url: url,
      tempPath: tempPath,
      userAgent: userAgent,
      maxBytes: maxBytes,
    ),
  );
}

String audioFileExtensionFor(String url) {
  final path = Uri.tryParse(url)?.path ?? '';
  final name = path.split('/').last;
  final dotIndex = name.lastIndexOf('.');
  if (dotIndex < 0 || dotIndex == name.length - 1) return 'mp3';

  final extension = name.substring(dotIndex + 1).toLowerCase();
  return RegExp(r'^[a-z0-9]{2,5}$').hasMatch(extension) ? extension : 'mp3';
}

Future<int> _downloadAudioFile({
  required String url,
  required String tempPath,
  required String userAgent,
  required int maxBytes,
}) async {
  final client = HttpClient();
  try {
    final request = await client.getUrl(Uri.parse(url));
    request.headers.set(HttpHeaders.userAgentHeader, userAgent);
    request.persistentConnection = false;

    final response = await request.close().timeout(const Duration(seconds: 60));
    if (response.statusCode != HttpStatus.ok) {
      await response.drain<void>();
      throw HttpException('HTTP ${response.statusCode}');
    }
    if (response.contentLength > maxBytes) {
      await response.drain<void>();
      throw const HttpException('Audio file exceeds the download limit');
    }

    final sink = File(tempPath).openWrite();
    var writtenBytes = 0;
    try {
      await for (final chunk in response.timeout(const Duration(seconds: 60))) {
        writtenBytes += chunk.length;
        if (writtenBytes > maxBytes) {
          throw const HttpException('Audio file exceeds the download limit');
        }
        sink.add(chunk);
      }
      await sink.flush();
    } finally {
      await sink.close();
    }

    if (writtenBytes == 0) {
      throw const FileSystemException('Empty audio response');
    }
    return writtenBytes;
  } finally {
    client.close(force: true);
  }
}
