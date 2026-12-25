import 'dart:convert';
import 'dart:io';

import 'package:aveska/data/models/json.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

/// The phone API of a watcher in memory, following docs/02-kontrak-data.md
/// closely enough for the sync rules: revisions, 409 with the latest
/// config, one-time pairing code, and revoked tokens.
class FakeWatcher {
  static const code = '482913';
  static const token = 'dev_test-token';

  Json? config;
  int revision = 0;
  bool reachable = true;
  bool revoked = false;
  String? pushToken;
  int tests = 0;
  final puts = <Json>[];
  final serverTokens = <String>[];

  /// Paths asked, in order.
  final log = <String>[];

  /// Another phone saves [cfg] directly on the watcher.
  void saveFromOtherPhone(Json cfg) {
    revision++;
    config = {...cfg, 'revision': revision};
  }

  Json _current() =>
      config ??
      {
        'v': 1,
        'revision': 0,
        'timezone': 'Asia/Jakarta',
        'quiet': {
          'enabled': false,
          'from': '22:00',
          'to': '07:00',
          'workspaceIds': <String>[],
        },
        'notify': {'telegram': true},
        'limits': {'ram': 90, 'disk': 80},
        'workspaces': <Json>[],
        'servers': <Json>[],
        'apps': <Json>[],
      };

  http.Client client() => MockClient(_handle);

  http.Response _json(int status, Object body) => http.Response(
    jsonEncode(body),
    status,
    headers: {'content-type': 'application/json'},
  );

  http.Response _error(int status, String code, String message) =>
      _json(status, {
        'v': 1,
        'error': {'code': code, 'message': message},
      });

  Future<http.Response> _handle(http.Request r) async {
    if (!reachable) throw const SocketException('connection refused');
    final path = r.url.path;
    log.add('${r.method} $path');
    if (r.method == 'POST' && path == '/v1/pair') {
      final body = jsonDecode(r.body) as Json;
      if (body['code'] != code) {
        return _error(401, 'unauthorized', 'Kode pairing salah');
      }
      return _json(200, {'v': 1, 'deviceId': 'd1', 'token': token});
    }
    if (revoked || r.headers['Authorization'] != 'Bearer $token') {
      return _error(401, 'unauthorized', 'Token tidak berlaku');
    }
    switch ((r.method, path)) {
      case ('GET', '/v1/config'):
        return _json(200, _current());
      case ('PUT', '/v1/config'):
        final body = jsonDecode(r.body) as Json;
        if (body['revision'] != revision) return _json(409, _current());
        revision++;
        config = {...body, 'revision': revision};
        puts.add(config!);
        return _json(200, config!);
      case ('GET', '/v1/state'):
        return http.Response(
          File('contracts/state.json').readAsStringSync(),
          200,
        );
      case ('GET', '/v1/alerts'):
        return http.Response(
          File('contracts/alerts.json').readAsStringSync(),
          200,
        );
      case ('PUT', '/v1/device/push'):
        pushToken = (jsonDecode(r.body) as Json)['token'] as String?;
        return http.Response('', 204);
      case ('POST', '/v1/test-notification'):
        tests++;
        return http.Response('', 202);
    }
    final serverToken = RegExp(
      r'^/v1/servers/([^/]+)/token$',
    ).firstMatch(path);
    if (r.method == 'POST' && serverToken != null) {
      final id = serverToken.group(1)!;
      final servers = (_current()['servers'] as List).cast<Json>();
      if (!servers.any((s) => s['id'] == id)) {
        return _error(404, 'not_found', 'VPS tidak dikenal');
      }
      serverTokens.add(id);
      return _json(200, {'v': 1, 'serverId': id, 'token': 'vps_$id'});
    }
    final history = RegExp(r'^/v1/apps/([^/]+)/history$').firstMatch(path);
    if (history != null) {
      return http.Response(
        File('contracts/app-history.json').readAsStringSync(),
        200,
      );
    }
    final mute = RegExp(r'^/v1/alerts/([^/]+)/mute$').firstMatch(path);
    if (mute != null) {
      if (mute.group(1) == 'al-resolved') {
        return _error(409, 'conflict', 'Alert sudah pulih');
      }
      final alert =
          ((jsonDecode(File('contracts/alerts.json').readAsStringSync())
                      as Json)['alerts']
                  as List)
              .first;
      return _json(200, {'v': 1, 'alert': alert});
    }
    return _error(404, 'not_found', 'Alamat tidak dikenal');
  }
}
