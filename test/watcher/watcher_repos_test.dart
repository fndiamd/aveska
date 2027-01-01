import 'dart:convert';
import 'dart:io';

import 'package:aveska/data/local/database.dart';
import 'package:aveska/data/local/db_workspace_repo.dart';
import 'package:aveska/data/models/config.dart';
import 'package:aveska/data/models/json.dart';
import 'package:aveska/data/ssh/key_store.dart';
import 'package:aveska/data/watcher/watcher_client.dart';
import 'package:aveska/data/watcher/watcher_link.dart';
import 'package:aveska/data/watcher/watcher_repos.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import '../helpers/db.dart';
import 'fake_watcher.dart';

final base = Uri.parse('https://watcher.example.com');

Json contract(String name) =>
    jsonDecode(File('contracts/$name').readAsStringSync()) as Json;

ServerConfig server(String id, String name) => ServerConfig(
  id: id,
  workspaceId: 'w-pribadi',
  name: name,
  mode: ConnectionMode.ssh,
  host: '203.0.113.10',
  port: 22,
  user: 'aveska',
);

/// One phone: its database, secure storage, and repos, talking to [watcher].
class Phone {
  Phone(this.watcher, {AppDatabase? db, MemoryVault? vault})
    : db = db ?? memoryDb(),
      vault = vault ?? MemoryVault() {
    session = WatcherSession(
      db: this.db,
      vault: this.vault,
      httpClient: watcher.client,
      now: () => DateTime.utc(2026, 12, 25, 10),
    );
    workspaces = DbWorkspaceRepo(
      this.db,
      onServerRemoved: (id) async => removed.add(id),
      onEdited: (edit) => repo.recordEdit(edit),
    );
    repo = RealWatcherRepo(session, workspaces);
  }

  final FakeWatcher watcher;
  final AppDatabase db;
  final MemoryVault vault;
  late final WatcherSession session;
  late final DbWorkspaceRepo workspaces;
  late final RealWatcherRepo repo;
  final removed = <String>[];

  Future<PairOutcome> pair() =>
      repo.pair(base: base, code: FakeWatcher.code, deviceName: 'HP Uji');

  Future<WatcherLink> link() async => (await repo.link())!;

  /// Lets the background sync started by an edit finish.
  Future<void> settle() => repo.sync();
}

void main() {
  late FakeWatcher watcher;
  setUp(() => watcher = FakeWatcher());

  group('client', () {
    WatcherClient client({String? token = FakeWatcher.token}) =>
        WatcherClient(base: base, token: token, client: watcher.client());

    test('reads every phone endpoint of the contract', () async {
      final pair = await client(token: null)
          .pair(code: FakeWatcher.code, deviceName: 'HP');
      expect(pair.token, FakeWatcher.token);
      final c = client();
      expect((await c.config()).revision, 0);
      expect(jsonDecode(await c.stateText())['v'], 1);
      expect((await c.alerts()).alerts, isNotEmpty);
      expect((await c.appHistory('a1', UptimeRange.day)).points, isNotEmpty);
      expect((await c.mute('al1', 30)).id, isNotEmpty);
      await c.setPushToken('fcm-1');
      expect(watcher.pushToken, 'fcm-1');
      await c.testNotification();
      expect(watcher.tests, 1);
    });

    test('maps failures to what the user can do', () async {
      await expectLater(
        client(token: null).pair(code: '000000', deviceName: 'HP'),
        throwsA(
          isA<WatcherFailure>()
              .having((f) => f.kind, 'kind', WatcherFailureKind.unauthorized)
              .having((f) => f.text, 'text', contains('Kode salah')),
        ),
      );
      await expectLater(
        client().serverToken('s9'),
        throwsA(
          isA<WatcherFailure>().having(
            (f) => f.message,
            'message',
            'VPS tidak dikenal',
          ),
        ),
      );
      await expectLater(
        client().mute('al-resolved', 30),
        throwsA(
          isA<WatcherFailure>().having(
            (f) => f.kind,
            'kind',
            WatcherFailureKind.conflict,
          ),
        ),
      );
      watcher.reachable = false;
      await expectLater(
        client().config(),
        throwsA(
          isA<WatcherFailure>().having(
            (f) => f.kind,
            'kind',
            WatcherFailureKind.unreachable,
          ),
        ),
      );
    });

    test('a site that is not a watcher is named as such', () async {
      final c = WatcherClient(
        base: base,
        token: 't',
        client: MockClient((_) async => http.Response('<html>', 404)),
      );
      await expectLater(
        c.config(),
        throwsA(
          isA<WatcherFailure>().having(
            (f) => f.text,
            'text',
            'Alamat ini bukan watcher Aveska.',
          ),
        ),
      );
      final html = WatcherClient(
        base: base,
        token: 't',
        client: MockClient((_) async => http.Response('<html>', 200)),
      );
      await expectLater(html.config(), throwsA(isA<WatcherFailure>()));
    });

    test('requests do not follow redirects', () async {
      final seen = <http.BaseRequest>[];
      final c = WatcherClient(
        base: base,
        token: 'dev_x',
        client: MockClient.streaming((req, _) async {
          seen.add(req);
          return http.StreamedResponse(
            const Stream.empty(),
            302,
            headers: {'location': 'https://other.example.com/v1/config'},
          );
        }),
      );
      await expectLater(c.config(), throwsA(isA<WatcherFailure>()));
      expect(seen, hasLength(1));
      expect(seen.single.followRedirects, isFalse);
    });

    test('parses watcher addresses', () {
      expect(
        WatcherClient.parseBase(' https://watcher.example.com/ ').toString(),
        'https://watcher.example.com',
      );
      expect(WatcherClient.parseBase('watcher.example.com'), isNull);
      expect(
        WatcherClient.parseBase('https://u:p@watcher.example.com'),
        isNull,
      );
      expect(WatcherClient.parseBase('ftp://watcher.example.com'), isNull);
      expect(WatcherClient.parseBase('http://watcher.example.com'), isNull);
    });
  });

  group('pairing', () {
    test('an empty watcher gets the phone config', () async {
      final phone = Phone(watcher);
      await phone.workspaces.saveServer(server('s1', 'db-prod-1'));
      expect(await phone.pair(), PairOutcome.sent);
      expect(watcher.revision, 1);
      expect((watcher.config!['servers'] as List).single['id'], 's1');
      final l = await phone.link();
      expect(l.revision, 1);
      expect(l.dirty, isFalse);
      expect(l.deviceId, 'd1');
      expect(await phone.vault.read('watcher.token'), FakeWatcher.token);
    });

    test('a new phone restores the config without host keys', () async {
      watcher.saveFromOtherPhone(contract('config.json'));
      final phone = Phone(watcher);
      expect(await phone.pair(), PairOutcome.restored);
      final cfg = await phone.workspaces.load();
      expect(cfg.servers.single.name, 'db-prod-1');
      expect(cfg.apps, hasLength(2));
      expect(cfg.revision, watcher.revision);
      expect(await DbHostKeyStore(phone.db).read('s1'), isNull);
      expect(watcher.puts, isEmpty);
    });

    test('both hold a config: the user chooses', () async {
      watcher.saveFromOtherPhone(contract('config.json'));
      final phone = Phone(watcher);
      await phone.workspaces.saveServer(server('s-mine', 'mine'));
      expect(await phone.pair(), PairOutcome.needsChoice);
      expect((await phone.link()).needsChoice, isTrue);
      expect(await phone.repo.sync(), SyncResult.needsChoice);

      await phone.repo.usePhoneConfig();
      expect((watcher.config!['servers'] as List).single['id'], 's-mine');
      expect((await phone.link()).needsChoice, isFalse);

      watcher.saveFromOtherPhone(contract('config.json'));
      await phone.repo.useWatcherConfig();
      final cfg = await phone.workspaces.load();
      expect(cfg.servers.single.id, 's1');
      expect(phone.removed, contains('s-mine'));
    });

    test('a wrong code stores nothing', () async {
      final phone = Phone(watcher);
      await expectLater(
        phone.repo.pair(base: base, code: '111111', deviceName: 'HP'),
        throwsA(isA<WatcherFailure>()),
      );
      expect(await phone.repo.link(), isNull);
      expect(await phone.vault.read('watcher.token'), isNull);
    });
  });

  group('sync', () {
    test('each edit is sent with the watcher revision', () async {
      final phone = Phone(watcher);
      await phone.pair();
      await phone.workspaces.saveServer(server('s1', 'db-prod-1'));
      await phone.settle();
      await phone.workspaces.saveRules(telegram: false);
      await phone.settle();
      expect(watcher.revision, 3);
      expect(watcher.config!['notify'], {'telegram': false});
      final l = await phone.link();
      expect(l.revision, 3);
      expect(l.dirty, isFalse);
    });

    test('the reminder is stored on the phone and sent', () async {
      final phone = Phone(watcher);
      await phone.pair();
      await phone.workspaces.saveServer(server('s1', 'db-prod-1'));
      await phone.workspaces.saveRules(
        remind: const Remind(daily: false, at: '07:30'),
      );
      await phone.settle();
      expect(watcher.config!['remind'], {'daily': false, 'at': '07:30'});
      expect((await phone.workspaces.load()).remind.at, '07:30');
    });

    test('a 409 applies the pending edit on top of the other phone', () async {
      final a = Phone(watcher);
      await a.workspaces.saveServer(server('s1', 'db-prod-1'));
      await a.pair();
      // Another phone renames the server and adds one.
      final other = Map<String, dynamic>.from(watcher.config!);
      other['servers'] = [
        server('s1', 'db-utama').toJson(),
        server('s2', 'web-1').toJson(),
      ];
      watcher.saveFromOtherPhone(other);

      await a.workspaces.saveRules(limits: const Limits(ram: 85, disk: 70));
      await a.settle();

      final names = [
        for (final s in watcher.config!['servers'] as List) s['name'],
      ];
      expect(names, ['db-utama', 'web-1']);
      expect(watcher.config!['limits'], {'ram': 85, 'disk': 70});
      final local = await a.workspaces.load();
      expect(local.servers.map((s) => s.name), ['db-utama', 'web-1']);
      expect(local.limits.ram, 85);
      expect((await a.link()).dirty, isFalse);
    });

    test('edits made offline go out when the watcher is back', () async {
      final phone = Phone(watcher);
      await phone.pair();
      watcher.reachable = false;
      await phone.workspaces.saveServer(server('s1', 'db-prod-1'));
      expect(await phone.repo.sync(), SyncResult.unreachable);
      expect((await phone.link()).dirty, isTrue);
      watcher.reachable = true;
      expect(await phone.repo.sync(), SyncResult.synced);
      expect((watcher.config!['servers'] as List).single['id'], 's1');
      expect((await phone.link()).dirty, isFalse);
    });

    test('pending edits lost in a restart make the user choose', () async {
      final db = memoryDb();
      final vault = MemoryVault();
      final before = Phone(watcher, db: db, vault: vault);
      await before.pair();
      watcher.reachable = false;
      await before.workspaces.saveServer(server('s1', 'db-prod-1'));
      await before.settle();
      // The app closes; another phone saves meanwhile.
      watcher.reachable = true;
      watcher.saveFromOtherPhone(contract('config.json'));
      final after = Phone(watcher, db: db, vault: vault);
      expect(await after.repo.sync(), SyncResult.needsChoice);
      expect((await after.link()).needsChoice, isTrue);
    });

    test('a newer watcher config replaces the clean local one', () async {
      final phone = Phone(watcher);
      await phone.workspaces.saveServer(server('s-old', 'lama'));
      await phone.pair();
      watcher.saveFromOtherPhone(contract('config.json'));
      expect(await phone.repo.sync(), SyncResult.synced);
      final cfg = await phone.workspaces.load();
      expect(cfg.servers.single.id, 's1');
      expect(phone.removed, ['s-old']);
      expect((await phone.link()).revision, watcher.revision);
    });

    test('a revoked phone is told so', () async {
      final phone = Phone(watcher);
      await phone.pair();
      watcher.revoked = true;
      expect(await phone.repo.sync(), SyncResult.revoked);
      expect((await phone.link()).revoked, isTrue);
      watcher.revoked = false;
      await phone.repo.sync();
      expect((await phone.link()).revoked, isFalse);
    });

    test('without a watcher nothing is sent', () async {
      final phone = Phone(watcher);
      await phone.workspaces.saveServer(server('s1', 'db-prod-1'));
      expect(await phone.repo.sync(), SyncResult.none);
      expect(watcher.log, isEmpty);
    });
  });

  test('a VPS token waits for the server to reach the watcher', () async {
    final phone = Phone(watcher);
    await phone.pair();
    watcher.reachable = false;
    await phone.workspaces.saveServer(server('s1', 'db-prod-1'));
    watcher.reachable = true;
    final t = await phone.repo.serverToken('s1');
    expect(t.token, 'vps_s1');
  });

  test('unpairing turns push off and forgets the token', () async {
    final phone = Phone(watcher);
    await phone.pair();
    await phone.repo.setPushToken('fcm-1');
    await phone.repo.unpair();
    expect(watcher.pushToken, isNull);
    expect(await phone.repo.link(), isNull);
    expect(await phone.vault.read('watcher.token'), isNull);
  });

  test('state falls back to the last one received', () async {
    final phone = Phone(watcher);
    final apps = WatcherAppRepo(phone.session);
    expect(await apps.state(), isNull);
    await phone.pair();
    final live = await apps.state();
    expect(live!.cached, isFalse);
    watcher.reachable = false;
    final last = await apps.state();
    expect(last!.cached, isTrue);
    expect(last.servers.single.id, live.servers.single.id);
  });

  test('alerts are empty without a watcher', () async {
    final phone = Phone(watcher);
    final alerts = WatcherAlertRepo(phone.session);
    expect((await alerts.list()).alerts, isEmpty);
    await phone.pair();
    expect((await alerts.list()).alerts, isNotEmpty);
  });
}
