import 'dart:convert';
import 'dart:io';

import 'package:aveska/data/format.dart';
import 'package:aveska/data/models/config.dart';
import 'package:aveska/data/models/health.dart';
import 'package:aveska/data/models/json.dart';
import 'package:aveska/data/models/snapshot.dart';
import 'package:aveska/data/models/watcher_state.dart';
import 'package:aveska/data/repos/repos.dart';
import 'package:aveska/features/monitor/resource_item.dart';
import 'package:flutter_test/flutter_test.dart';

Json _read(String path) => jsonDecode(File(path).readAsStringSync()) as Json;

const _server = ServerConfig(
  id: 's1',
  workspaceId: 'w1',
  name: 'db-prod-1',
  mode: ConnectionMode.tailscale,
  host: '100.64.0.12',
  port: 22,
  user: 'aveska',
);
const _limits = Limits(ram: 90, disk: 80);
final _now = DateTime.utc(2026, 12, 24, 10, 50);

Snapshot _snapshot({
  double? cpu,
  double? ram,
  double? disk,
  bool allUp = true,
}) {
  final j = _read('contracts/snapshot.json');
  final r = j['resources'] as Json;
  r['cpu'] = cpu;
  r['ram'] = ram;
  r['disk'] = disk;
  if (allUp) {
    for (final s in j['services'] as List<dynamic>) {
      (s as Json)['active'] = true;
    }
  }
  return Snapshot.fromJson(j);
}

ResourceItem _serverFrom(Snapshot s) => serverItem(
  server: _server,
  reading: (snapshot: s, failure: null),
  watch: null,
  limits: _limits,
);

AppWatch _watch({
  WatchStatus status = WatchStatus.ok,
  int? latency = 182,
  Duration ssl = const Duration(days: 60),
}) => AppWatch(
  id: 'a1',
  status: status,
  checkedAt: _now,
  httpStatus: status == WatchStatus.down ? null : 200,
  latencyMs: status == WatchStatus.down ? null : latency,
  uptime24h: 99.94,
  sslExpiresAt: _now.add(ssl),
  error: status == WatchStatus.down ? 'timeout' : null,
);

const _app = AppConfig(
  id: 'a1',
  workspaceId: 'w1',
  serverId: 's1',
  collectorApp: 'portal-data',
  name: 'Portal data',
  url: 'https://data.example.com',
  healthPath: '/up',
);

void main() {
  group('server', () {
    test('normal shows the connection mode', () {
      final i = _serverFrom(_snapshot(cpu: 30, ram: 50, disk: 40));
      expect(i.health, Health.ok);
      expect(i.subtitle, 'Tailscale');
      expect(i.metrics.map((m) => m.text), ['30%', '50%', '40%']);
    });

    test('disk at the limit needs checking', () {
      final i = _serverFrom(_snapshot(cpu: 30, ram: 50, disk: 80));
      expect(i.health, Health.warn);
      expect(i.subtitle, 'Disk 80%');
      expect(i.metrics[2].health, Health.warn);
    });

    test('disk is reported before RAM', () {
      final i = _serverFrom(_snapshot(cpu: 30, ram: 92, disk: 91));
      expect(i.subtitle, 'Disk 91%');
    });

    test('a stopped service needs checking', () {
      final i = _serverFrom(
        _snapshot(cpu: 30, ram: 50, disk: 40, allUp: false),
      );
      expect(i.health, Health.warn);
      expect(i.subtitle, 'laravel-worker mati');
    });

    test('bars turn critical from 95%', () {
      final i = _serverFrom(_snapshot(cpu: 97, ram: 50, disk: 40));
      expect(i.metrics[0].health, Health.down);
      expect(i.health, Health.ok, reason: 'CPU alone is not an alert rule');
    });

    test('unreadable values show a dash', () {
      final i = _serverFrom(_snapshot(cpu: null, ram: 50, disk: 40));
      expect(i.metrics[0].text, '–');
      expect(i.metrics[0].fraction, 0);
    });

    test('watcher down shows last contact and last values', () {
      final seen = _now.subtract(const Duration(minutes: 29));
      final i = serverItem(
        server: _server,
        reading: (snapshot: null, failure: ServerFailureKind.timeout),
        watch: ServerWatch(
          id: 's1',
          status: WatchStatus.down,
          lastHeartbeatAt: seen,
          last: const LastResources(cpu: 97, ram: 98, disk: 66),
        ),
        limits: _limits,
      );
      expect(i.health, Health.down);
      expect(i.subtitle, 'Kontak terakhir ${formatClock(seen)}');
      expect(i.metrics.map((m) => m.text), ['97%', '98%', '66%']);
    });

    test('SSH failures without a watcher', () {
      ResourceItem fail(ServerFailureKind k) => serverItem(
        server: _server,
        reading: (snapshot: null, failure: k),
        watch: null,
        limits: _limits,
      );
      expect(fail(ServerFailureKind.timeout).health, Health.down);
      expect(
        fail(ServerFailureKind.hostKeyChanged).subtitle,
        'Identitas server berubah',
      );
      expect(fail(ServerFailureKind.hostKeyChanged).health, Health.down);
      expect(fail(ServerFailureKind.auth).health, Health.warn);
      expect(
        fail(ServerFailureKind.noCollector).subtitle,
        'Collector belum terpasang',
      );
      expect(fail(ServerFailureKind.auth).metrics.first.text, '–');
    });
  });

  group('app', () {
    test('ok shows the host and numbers', () {
      final i = appItem(app: _app, watch: _watch(), now: _now);
      expect(i.health, Health.ok);
      expect(i.subtitle, 'data.example.com');
      expect(i.metrics.map((m) => m.text), ['182 ms', '99,9%', '60 hari']);
    });

    test('down', () {
      final i = appItem(
        app: _app,
        watch: _watch(status: WatchStatus.down),
        now: _now,
      );
      expect(i.health, Health.down);
      expect(i.subtitle, 'Tidak bisa diakses');
      expect(i.metrics[0].text, '–');
      expect(i.metrics[1].health, Health.down);
    });

    test('SSL under 14 days needs checking', () {
      final i = appItem(
        app: _app,
        watch: _watch(ssl: const Duration(days: 9, hours: 2)),
        now: _now,
      );
      expect(i.health, Health.warn);
      expect(i.subtitle, 'SSL 9 hari lagi');
      expect(i.metrics[2].health, Health.warn);
    });

    test('expired SSL', () {
      final i = appItem(
        app: _app,
        watch: _watch(ssl: const Duration(days: -1)),
        now: _now,
      );
      expect(i.subtitle, 'SSL sudah habis');
      expect(i.metrics[2].text, 'Habis');
      expect(i.metrics[2].health, Health.down);
    });

    test('no watcher yet', () {
      final i = appItem(app: _app, watch: null, now: _now);
      expect(i.health, Health.ok);
      expect(i.metrics.every((m) => m.text == '–'), isTrue);
    });
  });

  test('sorting puts problems first and keeps order otherwise', () {
    ResourceItem item(String id, Health h) => ResourceItem(
      kind: ResourceKind.server,
      id: id,
      workspaceId: 'w1',
      name: id,
      subtitle: '',
      health: h,
      metrics: const [],
    );
    final sorted = sortByHealth([
      item('a', Health.ok),
      item('b', Health.warn),
      item('c', Health.ok),
      item('d', Health.down),
      item('e', Health.warn),
    ]);
    expect(sorted.map((i) => i.id), ['d', 'b', 'e', 'a', 'c']);
  });

  group('format', () {
    test('percent', () {
      expect(formatPercent(48.2), '48%');
      expect(formatPercent(null), '–');
      expect(formatPercentFine(99.94), '99,9%');
      expect(formatPercentFine(100), '100%');
      expect(formatCount(15234), '15.234');
      expect(formatCount(999), '999');
      expect(formatCount(1000000), '1.000.000');
      expect(formatCount(0), '0');
      expect(formatCount(null), '–');
    });

    test('age', () {
      expect(formatAgo(_now, _now), 'baru saja');
      expect(
        formatAgo(_now.subtract(const Duration(minutes: 5)), _now),
        '5 mnt lalu',
      );
      expect(
        formatAgo(_now.subtract(const Duration(hours: 3)), _now),
        '3 jam lalu',
      );
      expect(
        formatAgo(_now.subtract(const Duration(days: 2)), _now),
        '2 hari lalu',
      );
    });

    test('host', () {
      expect(hostOf('https://data.example.com/up'), 'data.example.com');
      expect(hostOf('https://x.example.com:8443'), 'x.example.com:8443');
    });
  });
}
