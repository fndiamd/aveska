import 'dart:convert';
import 'dart:io';

import 'package:aveska/data/models/config.dart';
import 'package:aveska/data/models/json.dart';
import 'package:aveska/data/models/push_target.dart';
import 'package:aveska/data/models/snapshot.dart';
import 'package:aveska/data/models/watcher_misc.dart';
import 'package:aveska/data/models/watcher_state.dart';
import 'package:flutter_test/flutter_test.dart';

Json _read(String path) => jsonDecode(File(path).readAsStringSync()) as Json;

/// Every file in contracts/ and the reader that must accept it. A new
/// contract file fails the coverage test until it gets a reader here.
final Map<String, void Function(Json)> _readers = {
  'alerts.json': AlertPage.fromJson,
  'app-history.json': AppHistory.fromJson,
  'config.json': MonitorConfig.fromJson,
  'errors.json': ErrorReport.fromJson,
  'events.json': EventBatch.fromJson,
  'heartbeat.json': Heartbeat.fromJson,
  'history.json': MetricHistory.fromJson,
  'pair.json': (j) => PairResult.fromJson(j['response'] as Json),
  'server-token.json': ServerToken.fromJson,
  'snapshot.json': Snapshot.fromJson,
  'push.json': PushTarget.fromContract,
  'state.json': WatcherState.fromJson,
  'version.json': CollectorVersion.fromJson,
};

void main() {
  test('every contract file has a reader', () {
    final files = Directory('contracts')
        .listSync()
        .whereType<File>()
        .map((f) => f.uri.pathSegments.last)
        .where((n) => n.endsWith('.json'))
        .toSet();
    expect(files, _readers.keys.toSet());
  });

  for (final MapEntry(key: name, value: read) in _readers.entries) {
    test('reads contracts/$name', () => read(_read('contracts/$name')));
  }

  test('snapshot with every nullable field null, as the collector sends '
      'before its log readers exist', () {
    final json = _read('contracts/snapshot.json');
    // The nullable fields of the Go contract (internal/contract).
    final host = json['host'] as Json;
    for (final k in ['name', 'os', 'uptimeSec']) {
      host[k] = null;
    }
    final r = json['resources'] as Json;
    for (final k in r.keys.toList()) {
      r[k] = null;
    }
    for (final svc in json['services'] as List<dynamic>) {
      (svc as Json)['active'] = null;
    }
    json['security'] = {
      'failedLogins24h': null,
      'topFailedIp': null,
      'lastLogin': null,
    };
    json['traffic'] = null;
    final s = Snapshot.fromJson(json);
    expect(s.traffic, isNull);
    expect(s.host.name, isNull);
    expect(s.host.uptime, isNull);
    expect(s.resources.netRx, isNull);
    expect(s.services.every((x) => x.active == null && !x.stopped), isTrue);
    expect(s.security!.failedLogins24h, isNull);

    json['security'] = null;
    expect(Snapshot.fromJson(json).security, isNull);
  });

  test('network rates may have decimals', () {
    final json = _read('contracts/snapshot.json');
    (json['resources'] as Json)['netRx'] = 1234.5;
    expect(Snapshot.fromJson(json).resources.netRx, 1234.5);
  });

  test('snapshot values match the contract', () {
    final s = Snapshot.fromJson(_read('contracts/snapshot.json'));
    expect(s.host.name, 'db-prod-1');
    expect(s.sampledAt, DateTime.utc(2026, 12, 24, 10, 50));
    expect(s.resources.disk, 91.0);
    expect(s.resources.load, [1.4, 1.22, 1.08]);
    expect(s.services.where((x) => x.stopped).single.name, 'laravel-worker');
    expect(s.security!.lastLogin!.user, 'deploy');
    expect(s.apps.single.errors24h, 48);
    expect(s.security!.topFailedIp, '192.0.2.44');
    final t = s.traffic!;
    expect(t.requests1h, 15234);
    expect(t.status['5xx'], 12);
    expect(t.topIps.first, (key: '198.51.100.7', count: 2210));
    expect(t.topPaths.first.key, '/api/sync');
  });

  test('a snapshot from before Tahap 9 has no traffic', () {
    final j = _read('contracts/snapshot.json')..remove('traffic');
    expect(Snapshot.fromJson(j).traffic, isNull);
  });

  test('packages match the contract', () {
    final p = Snapshot.fromJson(_read('contracts/snapshot.json')).packages!;
    expect(p.upgradable, 12);
    expect(p.security, 3);
    expect(p.securityNames, ['libssl3', 'linux-image-generic', 'openssl']);
    expect(p.rebootRequired, isTrue);
    expect(p.rebootPackages, ['linux-image-6.8.0-51-generic']);
    expect(p.checkedAt, DateTime.utc(2026, 12, 24, 9, 50));
    expect(p.listsUpdatedAt, isNotNull);
  });

  test('an older collector differs from a server without package data', () {
    final j = _read('contracts/snapshot.json')..['packages'] = null;
    expect(Snapshot.fromJson(j).packages, isNull);
    expect(Snapshot.fromJson(j).reportsPackages, isTrue);
    j.remove('packages');
    expect(Snapshot.fromJson(j).packages, isNull);
    expect(Snapshot.fromJson(j).reportsPackages, isFalse);
  });

  test('daily reminder survives a round trip and defaults to on', () {
    final j = _read('contracts/config.json');
    expect(MonitorConfig.fromJson(j).toJson()['remind'], j['remind']);
    j['remind'] = {'daily': false, 'at': '07:30'};
    expect(MonitorConfig.fromJson(j).toJson()['remind'], j['remind']);
    j.remove('remind');
    final old = MonitorConfig.fromJson(j).remind;
    expect(old.daily, isTrue);
    expect(old.at, '09:00');
  });

  test('state and config values match the contract', () {
    final st = WatcherState.fromJson(_read('contracts/state.json'));
    expect(st.server('s1')!.status, WatchStatus.warning);
    expect(st.app('a2')!.httpStatus, isNull);
    expect(st.app('a2')!.error, 'timeout');

    final c = MonitorConfig.fromJson(_read('contracts/config.json'));
    expect(c.quiet.enabled, isFalse, reason: 'jam tenang mati secara default');
    expect(c.limits.disk, 80);
    expect(c.servers.single.mode, ConnectionMode.ssh);
    expect(c.apps.last.serverId, isNull);
  });

  test('unreadable values stay null, not zero', () {
    final j = _read('contracts/snapshot.json');
    final r = j['resources'] as Json;
    r['cpu'] = null;
    r['load'] = null;
    final s = Snapshot.fromJson(j);
    expect(s.resources.cpu, isNull);
    expect(s.resources.load, isNull);
  });

  test('rejects another contract version', () {
    final j = _read('contracts/snapshot.json')..['v'] = 2;
    expect(() => Snapshot.fromJson(j), throwsA(isA<ContractException>()));
  });

  test('ignores unknown fields', () {
    final j = _read('contracts/version.json')..['future'] = {'x': 1};
    expect(CollectorVersion.fromJson(j).collector, '0.1.0');
  });

  group('sample data in assets/fake has contract shapes', () {
    test('config and state', () {
      final c = MonitorConfig.fromJson(_read('assets/fake/config.json'));
      final st = WatcherState.fromJson(_read('assets/fake/state.json'));
      for (final s in c.servers) {
        expect(st.server(s.id), isNotNull, reason: s.id);
      }
      for (final a in c.apps) {
        expect(st.app(a.id), isNotNull, reason: a.id);
      }
    });

    test('snapshots', () {
      final files = Directory('assets/fake/snapshots').listSync();
      expect(files, isNotEmpty);
      for (final f in files.whereType<File>()) {
        Snapshot.fromJson(_read(f.path));
      }
    });
  });
}
