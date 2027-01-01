import 'dart:convert';

import 'package:aveska/data/collector_update.dart';
import 'package:aveska/data/github_releases.dart';
import 'package:aveska/data/local/database.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import '../helpers/db.dart';

CollectorRelease _v(String s) => CollectorRelease.tryParse(s)!;

void main() {
  group('version', () {
    test('only three plain numbers', () {
      expect(CollectorRelease.tryParse('0.4.0').toString(), '0.4.0');
      for (final bad in [
        null,
        '',
        'v0.4.0',
        '0.4',
        '0.4.0-rc1',
        '0.0.0-dev',
        '0.4.0\n',
        '0.4.0\nreboot',
        '0.4.0; reboot',
        r'0.4.$(id)',
        "0.4.0'",
        '0.4.99999',
      ]) {
        expect(CollectorRelease.tryParse(bad), isNull, reason: '$bad');
      }
    });

    test('offers only a newer one', () {
      expect(collectorUpdate('0.3.0', _v('0.4.0')).toString(), '0.4.0');
      expect(collectorUpdate('0.9.0', _v('0.10.0')).toString(), '0.10.0');
      expect(collectorUpdate('0.4.0', _v('0.4.0')), isNull);
      expect(collectorUpdate('1.0.0', _v('0.4.9')), isNull);
      expect(collectorUpdate('0.0.0-dev', _v('0.4.0')), isNull);
      expect(collectorUpdate('0.3.0', null), isNull);
    });
  });

  test('command is one line and checks before it installs', () {
    final cmd = collectorUpdateCommand(_v('0.4.0'));
    expect(cmd, isNot(matches(RegExp(r'[\r\n]'))));
    expect(cmd, startsWith("sh -c 'set -e; "));
    expect("'".allMatches(cmd).length, 2, reason: 'quotes stay balanced');
    expect(cmd, contains('/releases/download/v0.4.0;'));
    expect(
      cmd.indexOf('sha256sum -c'),
      inExclusiveRange(0, cmd.indexOf('sudo ')),
    );
  });

  group('GitHub releases', () {
    late AppDatabase db;
    late DateTime now;
    late List<http.Request> requests;
    late http.Response Function() answer;

    http.Response tag(Object? name) =>
        http.Response(jsonEncode({'tag_name': name}), 200);

    GithubReleases source() => GithubReleases(
      db,
      now: () => now,
      httpClient: () => MockClient((r) async {
        requests.add(r);
        return answer();
      }),
    );

    setUp(() {
      db = memoryDb();
      now = DateTime.utc(2027, 1, 2);
      requests = [];
      answer = () => tag('v0.4.0');
    });

    test('asks once a day, also after a restart', () async {
      expect('${await source().latest()}', '0.4.0');
      now = now.add(const Duration(hours: 23));
      answer = () => tag('v0.5.0');
      expect('${await source().latest()}', '0.4.0');
      expect(requests, hasLength(1));
      now = now.add(const Duration(hours: 1));
      expect('${await source().latest()}', '0.5.0');
      expect(requests, hasLength(2));
    });

    test('sends nothing about the servers', () async {
      await source().latest();
      expect('${requests.single.url}', '${GithubReleases.url}');
      expect(requests.single.headers.keys, ['Accept']);
      expect(requests.single.body, isEmpty);
    });

    test('a failure keeps the known version and waits an hour', () async {
      final s = source();
      await s.latest();
      now = now.add(const Duration(days: 1));
      answer = () => throw http.ClientException('offline');
      expect('${await s.latest()}', '0.4.0');
      now = now.add(const Duration(minutes: 59));
      await s.latest();
      expect(requests, hasLength(2));
      now = now.add(const Duration(minutes: 1));
      answer = () => tag('v0.5.0');
      expect('${await s.latest()}', '0.5.0');
    });

    test('unusable answers give no version', () async {
      for (final r in [
        http.Response('rate limited', 403),
        http.Response('<html>', 200),
        http.Response('[]', 200),
        tag(null),
        tag('0.4.0'),
        tag('v0.4.0; reboot'),
      ]) {
        db = memoryDb();
        answer = () => r;
        expect(await source().latest(), isNull, reason: r.body);
      }
    });

    test('a clock set back does not stop the checks', () async {
      await source().latest();
      now = DateTime.utc(2026);
      await source().latest();
      expect(requests, hasLength(2));
    });

    test('calls at the same time share one request', () async {
      final s = source();
      await Future.wait([s.latest(), s.latest()]);
      expect(requests, hasLength(1));
    });
  });
}
