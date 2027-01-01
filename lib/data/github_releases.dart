import 'dart:convert';

import 'package:http/http.dart' as http;

import 'collector_update.dart';
import 'local/database.dart';
import 'models/json.dart';

/// Reads the newest release from GitHub at most once a day and remembers it
/// in the local database. The request carries nothing about the servers.
class GithubReleases implements ReleaseSource {
  GithubReleases(
    this.db, {
    http.Client Function()? httpClient,
    this.now = DateTime.now,
  }) : _httpClient = httpClient ?? http.Client.new;

  static final url = Uri.https(
    'api.github.com',
    '/repos/fndiamd/aveska-collector/releases/latest',
  );
  static const every = Duration(days: 1);
  static const retryAfter = Duration(hours: 1);
  static const timeout = Duration(seconds: 10);
  static const _setting = 'collector.release';

  final AppDatabase db;
  final DateTime Function() now;
  final http.Client Function() _httpClient;

  Future<CollectorRelease?>? _running;

  @override
  Future<CollectorRelease?> latest() =>
      _running ??= _latest().whenComplete(() => _running = null);

  Future<CollectorRelease?> _latest() async {
    CollectorRelease? known;
    try {
      final at = now().millisecondsSinceEpoch;
      final text = await db.setting(_setting);
      if (text != null) {
        final saved = jsonDecode(text) as Json;
        known = CollectorRelease.tryParse(saved['version'] as String?);
        final next = saved['nextAt'] as int;
        // A time further away than one interval means the clock was wrong.
        if (at < next && next - at <= every.inMilliseconds) return known;
      }
      final fresh = await _fetch();
      known = fresh ?? known;
      final wait = fresh == null ? retryAfter : every;
      await db.putSetting(
        _setting,
        jsonEncode({
          'version': known?.toString(),
          'nextAt': at + wait.inMilliseconds,
        }),
      );
    } on Object {
      // Keep what is known.
    }
    return known;
  }

  Future<CollectorRelease?> _fetch() async {
    final client = _httpClient();
    try {
      final r = await client
          .get(url, headers: {'Accept': 'application/vnd.github+json'})
          .timeout(timeout);
      if (r.statusCode != 200) return null;
      final tag = (jsonDecode(utf8.decode(r.bodyBytes)) as Json)['tag_name'];
      return tag is String && tag.startsWith('v')
          ? CollectorRelease.tryParse(tag.substring(1))
          : null;
    } on Object {
      return null;
    } finally {
      client.close();
    }
  }
}
