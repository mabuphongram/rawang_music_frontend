import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:rawang_melodies/data/local/entity/entities.dart';
import 'package:rawang_melodies/data/remote/auth_service.dart';

class AlbumPurchaseService {
  static String get baseUrl => AuthService.baseUrl;

  static const sessionExpiredMessage =
      'Session expired. Please sign in again to continue.';

  static Future<List<AlbumPurchaseEntity>> fetchMine({String? albumId}) async {
    final query = albumId == null
        ? ''
        : '?albumId=${Uri.encodeQueryComponent(albumId)}';
    final uri = Uri.parse('$baseUrl/album-purchases/mine$query');
    final res = await _getWithRefresh(uri);

    if (res.statusCode == 200) {
      final body = json.decode(res.body);
      if (body is List) {
        return body
            .whereType<Map>()
            .map(
              (item) =>
                  AlbumPurchaseEntity.fromMap(Map<String, dynamic>.from(item)),
            )
            .toList();
      }
      return const [];
    }
    await AuthService.checkRevoked(res);
    if (res.statusCode == 401) throw Exception(sessionExpiredMessage);
    throw Exception(_errorMessage(res.body, 'Could not load payment status'));
  }

  static Future<AlbumPurchaseEntity> submit({
    required String albumId,
    required Uint8List bytes,
    required String filename,
  }) async {
    var res = await _sendSubmit(
      albumId: albumId,
      bytes: bytes,
      filename: filename,
    );
    if (res.statusCode == 401) {
      await AuthService.checkRevoked(res);
      await _refreshSession();
      res = await _sendSubmit(
        albumId: albumId,
        bytes: bytes,
        filename: filename,
      );
    }

    if (res.statusCode == 201) {
      return AlbumPurchaseEntity.fromMap(
        Map<String, dynamic>.from(json.decode(res.body) as Map),
      );
    }
    await AuthService.checkRevoked(res);
    if (res.statusCode == 401) throw Exception(sessionExpiredMessage);
    throw Exception(_errorMessage(res.body, 'Payment upload failed'));
  }

  static Future<http.Response> _getWithRefresh(Uri uri) async {
    var headers = await AuthService.authHeaders();
    var res = await http
        .get(uri, headers: headers)
        .timeout(const Duration(seconds: 10));
    if (res.statusCode != 401) return res;

    await AuthService.checkRevoked(res);
    await _refreshSession();
    headers = await AuthService.authHeaders();
    return http.get(uri, headers: headers).timeout(const Duration(seconds: 10));
  }

  static Future<http.Response> _sendSubmit({
    required String albumId,
    required Uint8List bytes,
    required String filename,
  }) async {
    final token = await AuthService.getToken();
    if (token == null) throw Exception(sessionExpiredMessage);

    final request = http.MultipartRequest(
      'POST',
      Uri.parse('$baseUrl/album-purchases'),
    );
    request.headers['Authorization'] = 'Bearer $token';
    request.headers['User-Agent'] = AuthService.appUserAgent;
    request.fields['albumId'] = albumId;
    request.files.add(
      http.MultipartFile.fromBytes('screenshot', bytes, filename: filename),
    );

    final streamed = await request.send().timeout(const Duration(seconds: 30));
    return http.Response.fromStream(streamed);
  }

  static Future<void> _refreshSession() async {
    try {
      await AuthService.refresh();
    } catch (_) {
      throw Exception(sessionExpiredMessage);
    }
  }

  static String _errorMessage(String body, String fallback) {
    try {
      final data = json.decode(body);
      if (data is Map && data['error'] != null) {
        return data['error'].toString();
      }
    } catch (_) {}
    return fallback;
  }
}
