import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';
import '../config/app_config.dart';

class ApiException implements Exception {
  const ApiException(this.message, {this.statusCode});

  final String message;
  final int? statusCode;

  @override
  String toString() => message;
}

class ApiClient {
  ApiClient({
    http.Client? httpClient,
    String? baseUrl,
    String? Function()? accessTokenProvider,
    Future<String?> Function()? tokenRefresher,
  })  : _httpClient = httpClient ?? http.Client(),
        _baseUrl = (baseUrl ?? AppConfig.apiBaseUrl).replaceAll(RegExp(r'/$'), ''),
        _customTokenProvider = accessTokenProvider,
        _customTokenRefresher = tokenRefresher;

  final http.Client _httpClient;
  final String _baseUrl;
  final String? Function()? _customTokenProvider;
  final Future<String?> Function()? _customTokenRefresher;

  // Caché ligero para catálogos casi estáticos (ej. /currencies) y deduplicación de GET en vuelo
  static const _staticCachePaths = {'/currencies'};
  static const _staticCacheTtl = Duration(minutes: 10);
  final Map<String, ({dynamic data, DateTime expiresAt})> _cache = {};
  final Map<String, Future<dynamic>> _inFlightGets = {};

  // Single-flight para evitar múltiples refreshSession() simultáneos al abrir la app
  Future<String?>? _refreshingToken;

  Future<dynamic> get(String path, {Map<String, String>? query}) async {
    final uri = _buildUri(path, query);
    final cacheKey = uri.toString();
    final isStatic = _staticCachePaths.contains(path) && (query == null || query.isEmpty);

    if (isStatic) {
      final cached = _cache[cacheKey];
      if (cached != null && DateTime.now().isBefore(cached.expiresAt)) {
        return cached.data;
      }
    }

    final existing = _inFlightGets[cacheKey];
    if (existing != null) {
      return existing;
    }

    final future = () async {
      final response = await _sendWithAuthRetry(
        (headers) => _httpClient.get(uri, headers: headers),
      );
      final decoded = _handleResponse(response);
      if (isStatic) {
        _cache[cacheKey] = (data: decoded, expiresAt: DateTime.now().add(_staticCacheTtl));
      }
      return decoded;
    }();

    _inFlightGets[cacheKey] = future;
    try {
      return await future;
    } finally {
      _inFlightGets.remove(cacheKey);
    }
  }

  Future<dynamic> post(String path, {Object? body}) async {
    final uri = _buildUri(path);
    final encoded = body == null ? null : jsonEncode(body);
    final response = await _sendWithAuthRetry(
      (headers) => _httpClient.post(uri, headers: headers, body: encoded),
    );
    return _handleResponse(response);
  }

  Future<dynamic> put(String path, {Object? body}) async {
    final uri = _buildUri(path);
    final encoded = body == null ? null : jsonEncode(body);
    final response = await _sendWithAuthRetry(
      (headers) => _httpClient.put(uri, headers: headers, body: encoded),
    );
    return _handleResponse(response);
  }

  Future<dynamic> patch(String path, {Object? body}) async {
    final uri = _buildUri(path);
    final encoded = body == null ? null : jsonEncode(body);
    final response = await _sendWithAuthRetry(
      (headers) => _httpClient.patch(uri, headers: headers, body: encoded),
    );
    return _handleResponse(response);
  }

  Future<dynamic> delete(String path) async {
    final uri = _buildUri(path);
    final response = await _sendWithAuthRetry(
      (headers) => _httpClient.delete(uri, headers: headers),
    );
    return _handleResponse(response);
  }

  /// Envía la solicitud garantizando un token vigente y, si el servidor responde
  /// 401 (por ejemplo al reanudar la app con un JWT recién expirado), refresca
  /// la sesión una sola vez y reintenta de forma transparente.
  Future<http.Response> _sendWithAuthRetry(
    Future<http.Response> Function(Map<String, String> headers) send,
  ) async {
    final token = await _resolveAccessToken();
    final firstResponse = await send(_buildHeaders(token));
    if (firstResponse.statusCode != 401) {
      return firstResponse;
    }

    final refreshedToken = await _refreshAccessToken();
    if (refreshedToken == null || refreshedToken.isEmpty) {
      return firstResponse;
    }

    return send(_buildHeaders(refreshedToken));
  }

  Future<String> _resolveAccessToken() async {
    if (_customTokenProvider != null) {
      final token = _customTokenProvider();
      if (token == null || token.isEmpty) {
        throw const ApiException('Sesión no autenticada.', statusCode: 401);
      }
      return token;
    }

    final auth = Supabase.instance.client.auth;
    final session = auth.currentSession;
    if (session == null) {
      throw const ApiException('Sesión no autenticada.', statusCode: 401);
    }

    final expiresAtSec = session.expiresAt;
    final nowSec = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final isExpiringSoon = session.isExpired || (expiresAtSec != null && expiresAtSec <= nowSec + 45);

    if (isExpiringSoon) {
      final fresh = await _refreshAccessToken();
      if (fresh != null && fresh.isNotEmpty) {
        return fresh;
      }
    }

    return session.accessToken;
  }

  Future<String?> _refreshAccessToken() {
    final pending = _refreshingToken;
    if (pending != null) {
      return pending;
    }

    final future = () async {
      try {
        if (_customTokenRefresher != null) {
          return await _customTokenRefresher();
        }
        final res = await Supabase.instance.client.auth.refreshSession();
        return res.session?.accessToken ?? Supabase.instance.client.auth.currentSession?.accessToken;
      } catch (_) {
        return Supabase.instance.client.auth.currentSession?.accessToken;
      }
    }();

    _refreshingToken = future;
    future.whenComplete(() {
      if (identical(_refreshingToken, future)) {
        _refreshingToken = null;
      }
    });
    return future;
  }

  Uri _buildUri(String path, [Map<String, String>? query]) {
    final normalizedPath = path.startsWith('/') ? path : '/$path';
    final uri = Uri.parse('$_baseUrl$normalizedPath');
    if (query == null || query.isEmpty) {
      return uri;
    }
    return uri.replace(queryParameters: query);
  }

  Map<String, String> _buildHeaders(String token) {
    return {
      'Authorization': 'Bearer $token',
      'Content-Type': 'application/json',
      'Accept': 'application/json',
    };
  }

  dynamic _handleResponse(http.Response response) {
    final decoded = response.body.isEmpty ? null : jsonDecode(response.body);
    if (response.statusCode >= 200 && response.statusCode < 300) {
      return decoded;
    }

    if (decoded is Map<String, dynamic>) {
      final rawMessage = decoded['message'];
      if (rawMessage is List && rawMessage.isNotEmpty) {
        throw ApiException(rawMessage.join('\n'), statusCode: response.statusCode);
      }
      if (rawMessage is String && rawMessage.isNotEmpty) {
        throw ApiException(rawMessage, statusCode: response.statusCode);
      }
    }

    throw ApiException(
      'Error en la solicitud (${response.statusCode}).',
      statusCode: response.statusCode,
    );
  }
}
