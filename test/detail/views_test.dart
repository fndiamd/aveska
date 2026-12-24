import 'dart:convert';
import 'dart:io';

import 'package:aveska/data/models/config.dart';
import 'package:aveska/data/models/health.dart';
import 'package:aveska/data/models/json.dart';
import 'package:aveska/data/models/snapshot.dart';
import 'package:aveska/data/models/watcher_state.dart';
import 'package:aveska/data/repos/repos.dart';
import 'package:aveska/features/app_detail/app_view.dart';
import 'package:aveska/features/monitor/resource_item.dart';
import 'package:aveska/features/server_detail/server_view.dart';
import 'package:aveska/widgets/detail_parts.dart';
import 'package:flutter_test/flutter_test.dart';

Json _read(String path) => jsonDecode(File(path).readAsStringSync()) as Json;

final _now = DateTime.utc(2026, 12, 24, 10, 50);
const _limits = Limits(ram: 90, disk: 80);
const _app = AppConfig(
  id: 'a1',
  workspaceId: 'w1',
  serverId: 's1',
  collectorApp: 'portal-data',
  name: 'Portal data',
  url: 'https://data.example.com',
  healthPath: '/up',
);

AppWatch _watch({WatchStatus status = WatchStatus.ok}) => AppWatch(
  id: 'a1',
  status: status,
  checkedAt: _now,
  httpStatus: status == WatchStatus.down ? null : 200,
  latencyMs: status == WatchStatus.down ? null : 182,
  uptime24h: 99.9,
  sslExpiresAt: _now.add(const Duration(days: 60)),
  error: status == WatchStatus.down ? 'timeout' : null,
);

CollectorEntry _collector({Duration queueAge = Duration.zero}) => (
  app: CollectorApp(
    name: 'portal-data',
    type: 'laravel',
    queueSeenAt: _now.subtract(queueAge),
    schedulerSeenAt: _now,
    errors24h: 0,
  ),
  sampledAt: _now,
);

void main() {
  group('server advice', () {
    final contract = Snapshot.fromJson(_read('contracts/snapshot.json'));

    test('contract snapshot: disk, stopped service, failed logins', () {
      final a = serverAdvice(
        snapshot: contract,
        failure: null,
        watch: null,
        limits: _limits,
      );
      expect(a.map((x) => x.title), [
        'Disk 91% terpakai',
        'laravel-worker berhenti',
        '87 login SSH gagal dalam 24 jam',
      ]);
      expect(a.last.tone, AdviceTone.info);
    });

    test('down per watcher says when it was last seen', () {
      final a = serverAdvice(
        snapshot: null,
        failure: ServerFailureKind.timeout,
        watch: ServerWatch(
          id: 's1',
          status: WatchStatus.down,
          lastHeartbeatAt: _now,
          last: null,
        ),
        limits: _limits,
      );
      expect(a.single.tone, AdviceTone.down);
      expect(a.single.title, 'Server tidak merespons');
    });

    test('changed host key uses the fixed message', () {
      final a = serverAdvice(
        snapshot: null,
        failure: ServerFailureKind.hostKeyChanged,
        watch: null,
        limits: _limits,
      );
      expect(a.single.detail, 'Identitas server berubah. Koneksi dihentikan.');
    });
  });

  group('app', () {
    test('queue is judged against the sample time', () {
      expect(stoppedWorker(_collector()), isNull);
      expect(
        stoppedWorker(_collector(queueAge: const Duration(minutes: 6))),
        'Queue',
      );
    });

    test('card warns when the queue stopped', () {
      final i = appItem(
        app: _app,
        watch: _watch(),
        now: _now,
        collector: _collector(queueAge: const Duration(minutes: 15)),
      );
      expect(i.health, Health.warn);
      expect(i.subtitle, 'Queue berhenti');
    });

    test('checks list HTTP, SSL, queue and scheduler', () {
      final c = appChecks(
        watch: _watch(),
        collector: _collector(queueAge: const Duration(minutes: 15)),
        sslDays: 60,
      );
      expect(c.map((x) => (x.name, x.state)), [
        ('HTTP', 'Lolos'),
        ('SSL', 'Lolos'),
        ('Queue', 'Berhenti'),
        ('Scheduler', 'Lolos'),
      ]);
    });

    test('down with its VPS down points at the VPS', () {
      final a = appAdvice(
        app: _app,
        watch: _watch(status: WatchStatus.down),
        server: const ServerConfig(
          id: 's1',
          workspaceId: 'w1',
          name: 'db-prod-1',
          mode: ConnectionMode.ssh,
          host: '203.0.113.10',
          port: 22,
          user: 'aveska',
        ),
        serverDown: true,
        collector: null,
        sslDays: 60,
      );
      expect(a.first.title, 'Kemungkinan VPS mati');
    });

    test('all fine', () {
      final a = appAdvice(
        app: _app,
        watch: _watch(),
        server: null,
        serverDown: false,
        collector: _collector(),
        sslDays: 60,
      );
      expect(a.single.tone, AdviceTone.ok);
    });
  });
}
