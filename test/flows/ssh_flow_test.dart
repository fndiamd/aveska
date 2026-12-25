import 'dart:convert';
import 'dart:io';

import 'package:aveska/data/clock.dart';
import 'package:aveska/data/local/db_workspace_repo.dart';
import 'package:aveska/data/models/config.dart';
import 'package:aveska/data/providers.dart';
import 'package:aveska/data/repos/ssh_server_repo.dart';
import 'package:aveska/data/ssh/host_keys.dart';
import 'package:aveska/data/ssh/key_store.dart';
import 'package:aveska/data/ssh/ssh_link.dart';
import 'package:aveska/data/ssh/ssh_pool.dart';
import 'package:aveska/data/watcher/watcher_repos.dart';
import 'package:aveska/main.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/db.dart';
import '../helpers/harness.dart';
import '../ssh/fake_connector.dart';

const _config = '''
{"v": 1, "revision": 1, "timezone": "Asia/Jakarta",
 "quiet": {"enabled": false, "from": "22:00", "to": "07:00", "workspaceIds": []},
 "limits": {"ram": 90, "disk": 80},
 "workspaces": [{"id": "w1", "name": "Pribadi"}],
 "servers": [{"id": "s1", "workspaceId": "w1", "name": "db-prod-1",
   "mode": "ssh", "host": "vps", "port": 22, "user": "aveska"}],
 "apps": []}
''';

/// The app as on a real phone, with SSH replaced by [FakeConnector].
class RealPhone {
  RealPhone() {
    vps = connector.add('vps');
    vps.answers['snapshot'] = File('contracts/snapshot.json')
        .readAsStringSync();
    vps.answers['history cpu 24h'] = File('contracts/history.json')
        .readAsStringSync();
  }

  final connector = FakeConnector();
  late final FakeServer vps;
  final hostKeys = MemoryHostKeyStore();
  final keys = MemoryKeyStore();
  late final SshServerRepo repo;

  /// Without [withKey] the phone starts with no SSH key.
  Future<void> pump(WidgetTester tester, {bool withKey = true}) async {
    setScreen(tester);
    if (withKey) {
      await keys.import(File('test/fixtures/keys/ed25519').readAsStringSync());
    }
    final pool = SshPool(connector: connector, keys: keys, hostKeys: hostKeys);
    repo = SshServerRepo(pool);
    final db = memoryDb();
    addTearDown(db.close);
    await tester.runAsync(
      () => db.transaction(
        () => writeConfig(db, MonitorConfig.fromJson(jsonDecode(_config))),
      ),
    );
    final workspaces = DbWorkspaceRepo(db);
    final session = WatcherSession(db: db, vault: MemoryVault());
    await tester.pumpWidget(
      ProviderScope(
        retry: (_, _) => null,
        overrides: [
          sampleDataProvider.overrideWithValue(false),
          clockProvider.overrideWithValue(
            FixedClock(DateTime.utc(2026, 12, 24, 10, 15)),
          ),
          keyStoreProvider.overrideWithValue(keys),
          connectionControlProvider.overrideWithValue(repo),
          serverRepoProvider.overrideWithValue(repo),
          workspaceRepoProvider.overrideWithValue(workspaces),
          // No watcher is paired.
          appRepoProvider.overrideWithValue(WatcherAppRepo(session)),
          alertRepoProvider.overrideWithValue(WatcherAlertRepo(session)),
          watcherRepoProvider.overrideWithValue(
            RealWatcherRepo(session, workspaces),
          ),
        ],
        child: const AveskaApp(),
      ),
    );
    await tester.pumpAndSettle();
  }
}

void main() {
  testWidgets('reads the server over SSH', (tester) async {
    final phone = RealPhone();
    await phone.hostKeys.write('s1', keyA);
    await phone.pump(tester);
    expect(find.text('db-prod-1'), findsOneWidget);
    expect(find.text('48%'), findsOneWidget);
    expect(find.textContaining('Data contoh'), findsNothing);
    expect(phone.connector.commands, ['snapshot']);
  });

  testWidgets('a changed host key blocks until the user confirms', (
    tester,
  ) async {
    final phone = RealPhone();
    await phone.hostKeys.write('s1', keyA);
    phone.vps.hostKey = keyB;
    await phone.pump(tester);

    expect(find.text('Identitas server berubah'), findsOneWidget);
    expect(find.text('48%'), findsNothing);
    expect(phone.connector.commands, isEmpty);

    await tapOn(tester, find.text('db-prod-1'));
    await tapOn(tester, find.text('Tinjau identitas baru'));
    expect(find.textContaining('SHA256:AAAA'), findsWidgets);
    expect(find.textContaining('SHA256:BBBB'), findsWidgets);

    // Nothing to approve with one tap: the button waits for the checkbox.
    final trust = find.widgetWithText(FilledButton, 'Percayai identitas baru');
    expect(tester.widget<FilledButton>(trust).onPressed, isNull);
    expect(await phone.hostKeys.read('s1'), keyA);

    await tapOn(tester, find.byType(Checkbox));
    await tapOn(tester, trust);
    expect(await phone.hostKeys.read('s1'), keyB);
    expect(phone.connector.commands, contains('snapshot'));
    expect(find.text('Identitas server'), findsNothing);
  });

  testWidgets('an unreachable server keeps its last data with its age', (
    tester,
  ) async {
    final phone = RealPhone();
    await phone.hostKeys.write('s1', keyA);
    await phone.pump(tester);
    expect(find.text('48%'), findsOneWidget);

    phone.vps.refuse = SshErrorKind.unreachable;
    await phone.repo.closeAll();
    await tester.fling(vertical.first, const Offset(0, 400), 1000);
    await tester.pumpAndSettle();

    expect(find.textContaining('Tidak menjawab, data'), findsOneWidget);
    expect(find.text('48%'), findsOneWidget);
  });

  testWidgets('connections close in the background and reopen after', (
    tester,
  ) async {
    final phone = RealPhone();
    await phone.hostKeys.write('s1', keyA);
    await phone.pump(tester);
    expect(phone.repo.pool.openCount, 1);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    await tester.pump();
    expect(phone.repo.pool.openCount, 0);
    expect(phone.connector.links.single.isClosed, isTrue);

    // No polling while hidden.
    final reads = phone.connector.commands.length;
    await tester.pump(const Duration(seconds: 30));
    expect(phone.connector.commands.length, reads);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(phone.connector.connects, 2);
    expect(phone.repo.pool.openCount, 1);
  });

  testWidgets('polls snapshot while in the foreground', (tester) async {
    final phone = RealPhone();
    await phone.hostKeys.write('s1', keyA);
    await phone.pump(tester);
    await tester.pump(const Duration(seconds: 10));
    await tester.pump(const Duration(seconds: 10));
    expect(phone.connector.commands, ['snapshot', 'snapshot', 'snapshot']);
    expect(phone.connector.connects, 1);
  });

  testWidgets('without a key the card says so and nothing connects', (
    tester,
  ) async {
    final phone = RealPhone();
    await phone.hostKeys.write('s1', keyA);
    await phone.pump(tester);
    await phone.keys.delete();
    await phone.repo.closeAll();
    await tester.fling(vertical.first, const Offset(0, 400), 1000);
    await tester.pumpAndSettle();
    expect(find.textContaining('HP belum punya key'), findsOneWidget);
  });

  testWidgets('imports a key with passphrase from the settings', (
    tester,
  ) async {
    final phone = RealPhone();
    await phone.hostKeys.write('s1', keyA);
    await phone.pump(tester, withKey: false);

    await tapOn(tester, find.text('Setelan'));
    await tapOn(tester, find.text('SSH key HP ini'));
    expect(find.text('HP ini belum punya SSH key'), findsOneWidget);
    await tapOn(tester, find.text('Impor dari PC'));
    expect(find.text('Impor SSH key'), findsOneWidget);

    final pem = File('test/fixtures/keys/ed25519_pass').readAsStringSync();
    await tester.enterText(find.widgetWithText(TextField, 'Private key'), pem);
    await tapOn(tester, find.widgetWithText(FilledButton, 'Impor'));
    expect(find.text(KeyImportError.needsPassphrase.message), findsOneWidget);

    await tester.enterText(
      find.widgetWithText(TextField, 'Passphrase'),
      'rahasia-tes',
    );
    await tapOn(tester, find.widgetWithText(FilledButton, 'Impor'));
    expect(find.text('Public key HP ini'), findsOneWidget);
    final pub = File('test/fixtures/keys/ed25519_pass.pub')
        .readAsStringSync()
        .trim();
    expect(find.text(pub), findsOneWidget);
    expect((await phone.keys.current())!.publicKey, pub);
  });
}
