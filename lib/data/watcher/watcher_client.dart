import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../models/config.dart';
import '../models/json.dart';
import '../models/watcher_misc.dart';

/// Why a watcher request failed. Codes follow docs/02-kontrak-data.md.
enum WatcherFailureKind {
  /// No answer: the watcher, its domain, or the phone's network is down.
  unreachable,

  /// The phone token was revoked, or the pairing code is wrong.
  unauthorized,
  notFound,
  conflict,
  invalid,
  tooMany,
  unavailable,
}

class WatcherFailure implements Exception {
  const WatcherFailure(this.kind, [this.message]);

  final WatcherFailureKind kind;

  /// The watcher's own message, in Indonesian, when it sent one.
  final String? message;

  /// What to show the user.
  String get text =>
      message ??
      switch (kind) {
        WatcherFailureKind.unreachable =>
          'Watcher tidak terjangkau. Cek alamat dan koneksi.',
        WatcherFailureKind.unauthorized => 'HP ini tidak lagi terhubung ke watcher. Pasang ulang dengan kode baru.',
        WatcherFailureKind.notFound => 'Tidak ditemukan di watcher.',
        WatcherFailureKind.conflict => 'Data di watcher sudah berubah.',
        WatcherFailureKind.invalid => 'Watcher menolak data ini.',
        WatcherFailureKind.tooMany =>
          'Terlalu banyak percobaan. Tunggu sebentar.',
        WatcherFailureKind.unavailable => 'Watcher sedang bermasalah.',
      };

  @override
  String toString() => 'WatcherFailure(${kind.name})';
}

/// `PUT /v1/config` answered 409: another phone saved first.
class ConfigConflict implements Exception {
  const ConfigConflict(this.latest);

  /// What the watcher holds now.
  final MonitorConfig latest;

  @override
  String toString() => 'ConfigConflict(revision ${latest.revision})';
}

/// Ranges of `GET /v1/apps/{id}/history`.
enum UptimeRange {
  day('24h', '24 jam', Duration(days: 1)),
  week('7d', '7 hari', Duration(days: 7)),
  month('30d', '30 hari', Duration(days: 30));

  const UptimeRange(this.arg, this.label, this.length);

  final String arg;
  final String label;
  final Duration length;
}

/// HTTP client for the watcher API. Every request has a timeout; network
/// errors become [WatcherFailureKind.unreachable].
class WatcherClient {
  WatcherClient({
    required this.base,
    this.token,
    http.Client? client,
    this.timeout = const Duration(seconds: 10),
  }) : _http = client ?? http.Client();

  /// The watcher's address, such as `https://watcher.example.com`.
  final Uri base;

  /// The phone token (`dev_...`); null only for pairing.
  final String? token;
  final Duration timeout;
  final http.Client _http;

  void close() => _http.close();

  /// Parses and checks a watcher address typed by the user. Only https is
  /// accepted: every request carries the phone token.
  static Uri? parseBase(String text) {
    final u = Uri.tryParse(text.trim());
    if (u == null || u.scheme != 'https') return null;
    if (u.host.isEmpty || u.userInfo.isNotEmpty) return null;
    final path = u.path.endsWith('/')
        ? u.path.substring(0, u.path.length - 1)
        : u.path;
    return u.replace(path: path, query: null, fragment: null);
  }

  Uri _url(String path, [Map<String, String>? query]) => base.replace(
    path: '${base.path}$path',
    queryParameters: query == null || query.isEmpty ? null : query,
  );

  Future<http.Response> _send(
    String method,
    String path, {
    Json? body,
    Map<String, String>? query,
  }) async {
    final req = http.Request(method, _url(path, query))
      // A redirect would resend the token, possibly to another host.
      ..followRedirects = false;
    req.headers['Accept'] = 'application/json';
    if (token != null) req.headers['Authorization'] = 'Bearer $token';
    if (body != null) {
      req.headers['Content-Type'] = 'application/json';
      req.body = jsonEncode(body);
    }
    try {
      final streamed = await _http.send(req).timeout(timeout);
      return await http.Response.fromStream(streamed).timeout(timeout);
    } on TimeoutException {
      throw const WatcherFailure(WatcherFailureKind.unreachable);
    } on SocketException {
      throw const WatcherFailure(WatcherFailureKind.unreachable);
    } on HandshakeException {
      throw const WatcherFailure(
        WatcherFailureKind.unreachable,
        'Sertifikat HTTPS watcher tidak valid.',
      );
    } on http.ClientException {
      throw const WatcherFailure(WatcherFailureKind.unreachable);
    }
  }

  Json _json(http.Response r) {
    try {
      return jsonDecode(utf8.decode(r.bodyBytes)) as Json;
    } on FormatException {
      throw const WatcherFailure(
        WatcherFailureKind.unavailable,
        'Jawaban watcher bukan JSON. Cek alamatnya.',
      );
    } on TypeError {
      throw const WatcherFailure(
        WatcherFailureKind.unavailable,
        'Jawaban watcher tidak dikenal. Cek alamatnya.',
      );
    }
  }

  /// Throws for any status other than [ok].
  void _expect(http.Response r, Set<int> ok) {
    if (ok.contains(r.statusCode)) return;
    String? message;
    try {
      final err = (jsonDecode(utf8.decode(r.bodyBytes)) as Json)['error'];
      if (err is Map) message = err['message'] as String?;
    } catch (_) {}
    final kind = switch (r.statusCode) {
      401 => WatcherFailureKind.unauthorized,
      404 => WatcherFailureKind.notFound,
      409 => WatcherFailureKind.conflict,
      400 || 413 => WatcherFailureKind.invalid,
      429 => WatcherFailureKind.tooMany,
      _ => WatcherFailureKind.unavailable,
    };
    // A 404 without the watcher's JSON means the address is not a watcher.
    if (kind == WatcherFailureKind.notFound && message == null) {
      message = 'Alamat ini bukan watcher Aveska.';
    }
    throw WatcherFailure(kind, message);
  }

  T _read<T>(Json json, T Function(Json) read) {
    try {
      return read(json);
    } on ContractException {
      rethrow;
    } catch (_) {
      throw ContractException('jawaban watcher tidak sesuai kontrak');
    }
  }

  /// `POST /v1/pair`.
  Future<PairResult> pair({
    required String code,
    required String deviceName,
  }) async {
    final r = await _send(
      'POST',
      '/v1/pair',
      body: {'v': contractVersion, 'code': code, 'deviceName': deviceName},
    );
    if (r.statusCode == 401) {
      throw const WatcherFailure(
        WatcherFailureKind.unauthorized,
        'Kode salah atau sudah habis. Buat kode baru dengan sudo aveska-watcher pair.',
      );
    }
    _expect(r, {200});
    return _read(_json(r), PairResult.fromJson);
  }

  /// `GET /v1/config`.
  Future<MonitorConfig> config() async {
    final r = await _send('GET', '/v1/config');
    _expect(r, {200});
    return _read(_json(r), MonitorConfig.fromJson);
  }

  /// `PUT /v1/config` with the revision in [config]. Throws
  /// [ConfigConflict] when the watcher holds a newer revision.
  Future<MonitorConfig> putConfig(MonitorConfig config) async {
    final r = await _send('PUT', '/v1/config', body: config.toJson());
    if (r.statusCode == 409) {
      throw ConfigConflict(_read(_json(r), MonitorConfig.fromJson));
    }
    _expect(r, {200});
    return _read(_json(r), MonitorConfig.fromJson);
  }

  /// `POST /v1/servers/{id}/token`.
  Future<ServerToken> serverToken(String serverId) async {
    final r = await _send(
      'POST',
      '/v1/servers/${Uri.encodeComponent(serverId)}/token',
    );
    _expect(r, {200});
    return _read(_json(r), ServerToken.fromJson);
  }

  /// `GET /v1/state` as received, so it can be kept for later.
  Future<String> stateText() async {
    final r = await _send('GET', '/v1/state');
    _expect(r, {200});
    return utf8.decode(r.bodyBytes);
  }

  /// `GET /v1/apps/{id}/history`.
  Future<AppHistory> appHistory(String appId, UptimeRange range) async {
    final r = await _send(
      'GET',
      '/v1/apps/${Uri.encodeComponent(appId)}/history',
      query: {'range': range.arg},
    );
    _expect(r, {200});
    return _read(_json(r), AppHistory.fromJson);
  }

  /// `GET /v1/alerts`, newest first.
  Future<AlertPage> alerts({String? before, int limit = 50}) async {
    final r = await _send(
      'GET',
      '/v1/alerts',
      query: {'limit': '$limit', 'before': ?before},
    );
    _expect(r, {200});
    return _read(_json(r), AlertPage.fromJson);
  }

  /// `POST /v1/alerts/{id}/mute`; 0 minutes unmutes.
  Future<Alert> mute(String id, int minutes) async {
    final r = await _send(
      'POST',
      '/v1/alerts/${Uri.encodeComponent(id)}/mute',
      body: {'v': contractVersion, 'minutes': minutes},
    );
    _expect(r, {200});
    final json = _json(r);
    checkVersion(json);
    return _read(json['alert'] as Json, Alert.fromJson);
  }

  /// `PUT /v1/device/push`; null removes the token.
  Future<void> setPushToken(String? pushToken) async {
    final r = await _send(
      'PUT',
      '/v1/device/push',
      body: {'v': contractVersion, 'token': pushToken},
    );
    _expect(r, {204});
  }

  /// `POST /v1/test-notification`.
  Future<void> testNotification() async {
    final r = await _send('POST', '/v1/test-notification');
    _expect(r, {202});
  }
}
