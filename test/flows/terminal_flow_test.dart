import 'package:aveska/data/repos/fake/fake_backend.dart';
import 'package:aveska/data/terminal/terminal_keyring.dart';
import 'package:aveska/features/terminal/terminal_key_sheets.dart';
import 'package:aveska/features/terminal/terminal_section.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:xterm2/flutter.dart' show TerminalView;

import '../helpers/harness.dart';
import '../ssh/fake_connector.dart';
import '../terminal/helpers.dart';

/// Hosts of the sample servers s1 (db-prod-1) and s2 (web-prod-1).
const _db = '203.0.113.10';
const _web = '203.0.113.11';

Finder _field(String label) => find.widgetWithText(TextFormField, label);

Future<void> _steps(WidgetTester tester, List<AppLifecycleState> states) async {
  for (final s in states) {
    tester.binding.handleAppLifecycleStateChanged(s);
  }
  await tester.pumpAndSettle();
}

Future<void> _away(WidgetTester tester) => _steps(tester, const [
  AppLifecycleState.inactive,
  AppLifecycleState.hidden,
  AppLifecycleState.paused,
]);

Future<void> _back(WidgetTester tester) => _steps(tester, const [
  AppLifecycleState.hidden,
  AppLifecycleState.inactive,
  AppLifecycleState.resumed,
]);

/// Puts [text] on the clipboard the app reads.
void _clipboard(WidgetTester tester, String text) {
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
    SystemChannels.platform,
    (call) async => call.method == 'Clipboard.getData' ? {'text': text} : null,
  );
  addTearDown(
    () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      null,
    ),
  );
}

/// Scrolls [finder] to the middle, clear of the bars, and taps it.
Future<void> _tapMiddle(WidgetTester tester, Finder finder) async {
  if (finder.evaluate().isEmpty) await scrollTo(tester, finder);
  Scrollable.ensureVisible(tester.element(finder), alignment: 0.5).ignore();
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  late TerminalPhone phone;
  late MovingClock clock;

  setUp(() {
    phone = TerminalPhone();
    clock = MovingClock(FakeBackend.recordedAt);
  });

  Future<void> pump(
    WidgetTester tester, {
    String location = '/server/s1',
    List<Override> more = const [],
    Size size = const Size(390, 844),
    double textScale = 1,
  }) => pumpApp(
    tester,
    location: location,
    clock: clock,
    size: size,
    textScale: textScale,
    overrides: [...phone.overrides, ...more],
  );

  FakeShell shell([int link = 0]) => phone.connector.links[link].shells.single;

  testWidgets('set up access: new key, test, fingerprint, save, open', (
    tester,
  ) async {
    phone.connector.add(_db);
    await pump(tester);
    await tapOn(tester, find.text('Atur akses terminal'));

    // Address from the server, the user from nobody.
    expect(find.widgetWithText(TextFormField, _db), findsOneWidget);
    await tapOn(tester, find.text('Simpan'));
    expect(find.text('Isi username untuk login.'), findsOneWidget);
    expect(find.text('Pilih key dulu.'), findsOneWidget);
    await tester.enterText(_field('Username'), 'aveska');
    await tapOn(tester, find.text('Simpan'));
    expect(find.textContaining('khusus monitoring'), findsOneWidget);
    await tester.enterText(_field('Username'), 'root');
    await tester.pumpAndSettle();
    expect(find.textContaining('root bisa mengubah'), findsOneWidget);
    await tester.enterText(_field('Username'), 'deploy');
    await tester.pumpAndSettle();
    expect(find.textContaining('root bisa mengubah'), findsNothing);

    await tapOn(tester, find.text('Buat atau impor key'));
    await tapOn(tester, find.text('Buat di HP ini'));
    await tapOn(tester, find.text('Buat key'));
    expect(find.textContaining('ssh-ed25519 '), findsOneWidget);
    expect(find.textContaining('authorized_keys'), findsOneWidget);
    await tapOn(tester, find.text('Selesai'));

    await tapOn(tester, find.text('Tes koneksi'));
    expect(find.text('Cocokkan identitas server'), findsOneWidget);
    expect(find.textContaining('SHA256:AAAA'), findsOneWidget);
    await tapOn(tester, find.text('Percayai dan tes lagi'));
    expect(find.text('Tes berhasil'), findsOneWidget);
    // The test leaves neither a connection nor an open key.
    expect(phone.connector.links.single.isClosed, isTrue);
    expect(phone.keyring.isOpen, isFalse);

    await tapOn(tester, find.text('Simpan'));
    final saved = (await phone.store.access('s1'))!;
    expect(saved.username, 'deploy');
    expect(saved.hostKey, keyA);
    await waitForSnackBar(tester);

    await tapOn(tester, find.text('Buka terminal'));
    expect(find.byType(TerminalView), findsOneWidget);
    expect(find.text('Terhubung'), findsOneWidget);
  });

  testWidgets('saving without a passed test asks first', (tester) async {
    await phone.addKey();
    await pump(tester);
    await tapOn(tester, find.text('Atur akses terminal'));
    await tester.enterText(_field('Username'), 'deploy');
    await tapOn(tester, find.text('Pilih key'));
    await tapOn(tester, find.text('Laptop (Ed25519)').last);
    await tapOn(tester, find.text('Tes koneksi'));
    expect(find.text('Server tidak terjangkau'), findsOneWidget);
    expect(find.textContaining('Tailscale aktif'), findsOneWidget);
    await tapOn(tester, find.text('Simpan'));
    expect(find.text('Simpan tanpa tes yang lolos?'), findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, 'Simpan'));
    await tester.pumpAndSettle();
    expect((await phone.store.access('s1'))!.hostKey, isNull);
  });

  testWidgets('changing the address drops the approved host key', (
    tester,
  ) async {
    await phone.addKey();
    await phone.addAccess('s1', _db);
    phone.connector.add('192.0.2.9', hostKey: keyB);
    await pump(tester);
    await _tapMiddle(tester, find.byTooltip('Menu akses terminal'));
    await tapOn(tester, find.text('Ubah akses terminal'));
    await tester.enterText(_field('Host'), '192.0.2.9');
    await tapOn(tester, find.text('Tes koneksi'));
    // Asked as a first connection, not compared with the old server.
    expect(find.text('Cocokkan identitas server'), findsOneWidget);
    await tapOn(tester, find.text('Percayai dan tes lagi'));
    await tapOn(tester, find.text('Simpan'));
    final saved = (await phone.store.access('s1'))!;
    expect(saved.host, '192.0.2.9');
    expect(saved.hostKey, keyB);
  });

  testWidgets('a changed host key: blocked, replaced only in the form', (
    tester,
  ) async {
    await phone.addKey();
    (await phone.addAccess('s1', _db)).hostKey = keyB;
    await pump(tester);
    await tapOn(tester, find.text('Buka terminal'));
    expect(find.text('Identitas server berubah'), findsOneWidget);
    expect(find.textContaining('SHA256:AAAA'), findsWidgets);
    expect(find.textContaining('SHA256:BBBB'), findsWidgets);
    expect(find.textContaining('Percayai'), findsNothing);
    expect(find.text('Coba lagi'), findsNothing);

    await tapOn(tester, find.text('Buka akses terminal'));
    await tapOn(tester, find.text('Tes koneksi'));
    final replace = find.widgetWithText(
      OutlinedButton,
      'Ganti identitas dan tes lagi',
    );
    expect(tester.widget<OutlinedButton>(replace).onPressed, isNull);
    await tapOn(tester, find.byType(Checkbox));
    await tapOn(tester, replace);
    expect(find.text('Tes berhasil'), findsOneWidget);
    // Not stored before saving.
    expect((await phone.store.access('s1'))!.hostKey, keyA);
    await tapOn(tester, find.text('Simpan'));
    expect((await phone.store.access('s1'))!.hostKey, keyB);
  });

  testWidgets('three tabs, then the limit; leaving keeps them', (tester) async {
    await phone.addKey();
    await phone.addAccess('s1', _db);
    await phone.addAccess('s2', _web);
    await pump(tester);
    await tapOn(tester, find.text('Buka terminal'));

    Future<void> add(String name) async {
      await tester.tap(find.byTooltip('Tab baru'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ListTile, name));
      await tester.pumpAndSettle();
    }

    await add('db-prod-1');
    expect(find.text('db-prod-1 (2)'), findsOneWidget);
    await add('web-prod-1');
    expect(find.text('3/3'), findsOneWidget);
    expect(find.byTooltip('Tab baru'), findsNothing);
    expect(find.byTooltip(tabLimitMessage), findsOneWidget);

    await tester.tap(find.byTooltip('Kembali, tab tetap terbuka'));
    await tester.pumpAndSettle();
    expect(phone.connector.links.where((l) => l.isClosed), isEmpty);
    await tester.tap(find.text('3 sesi terminal terbuka'));
    await tester.pumpAndSettle();

    // A connected tab asks before it closes.
    await tester.tap(find.byTooltip('Tutup web-prod-1'));
    await tester.pumpAndSettle();
    expect(find.text('Tutup web-prod-1?'), findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, 'Tutup tab'));
    await tester.pumpAndSettle();
    expect(phone.connector.links.last.isClosed, isTrue);
    expect(find.text('2/3'), findsOneWidget);
  });

  testWidgets('key row: sticky Ctrl, arrows, symbols, paste', (tester) async {
    await phone.addKey();
    await phone.addAccess('s1', _db);
    await pump(tester);
    await tapOn(tester, find.text('Buka terminal'));
    final typed = shell().typed;

    await tapOn(tester, find.text('Esc'));
    await tapOn(tester, find.text('Ctrl'));
    tester
        .widget<TerminalView>(find.byType(TerminalView))
        .terminal
        .textInput('c');
    await tapOn(tester, find.bySemanticsLabel('Panah atas'));
    await tapOn(tester, find.text('|'));
    expect(typed.toString(), '\x1b\x03\x1b[A|');

    // One line goes straight in, several lines only after a look.
    typed.clear();
    _clipboard(tester, 'uptime');
    await tapOn(tester, find.text('Tempel'));
    expect(typed.toString(), 'uptime');
    typed.clear();
    _clipboard(tester, 'cd /tmp\nrm -rf data');
    await tapOn(tester, find.text('Tempel'));
    expect(find.textContaining('rm -rf data'), findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, 'Batal'));
    await tester.pumpAndSettle();
    expect(typed.toString(), isEmpty);
    await tapOn(tester, find.text('Tempel'));
    await tester.tap(find.widgetWithText(TextButton, 'Tempel').last);
    await tester.pumpAndSettle();
    expect(typed.toString(), 'cd /tmp\rrm -rf data');
  });

  testWidgets('typing reaches the shell from the phone keyboard', (
    tester,
  ) async {
    await phone.addKey();
    await phone.addAccess('s1', _db);
    await pump(tester);
    await tapOn(tester, find.text('Buka terminal'));
    await tester.tap(find.byType(TerminalView));
    await tester.pump(const Duration(seconds: 1));
    expect(tester.testTextInput.isVisible, isTrue);
    // The size sent is the one on screen, not the 80x24 default.
    final view = tester.widget<TerminalView>(find.byType(TerminalView));
    expect(shell().sizes.last, (
      view.terminal.viewWidth,
      view.terminal.viewHeight,
    ));
    expect(view.terminal.viewWidth, lessThan(80));
  });

  testWidgets('disconnected: buffer stays, reconnect only on request', (
    tester,
  ) async {
    await phone.addKey();
    await phone.addAccess('s1', _db);
    await pump(tester);
    await tapOn(tester, find.text('Buka terminal'));
    shell().end();
    await tester.pumpAndSettle();
    expect(find.text('Terputus'), findsOneWidget);
    expect(find.byType(TerminalView), findsOneWidget);
    expect(phone.connector.connects, 1);
    await tapOn(tester, find.text('Sambungkan lagi'));
    expect(phone.connector.connects, 2);
    expect(find.text('Terhubung'), findsOneWidget);
  });

  testWidgets('locks after a minute away, not sooner', (tester) async {
    await phone.addKey();
    await phone.addAccess('s1', _db);
    await pump(tester);
    await tapOn(tester, find.text('Buka terminal'));

    await _away(tester);
    clock.value = clock.value.add(const Duration(seconds: 30));
    await _back(tester);
    expect(find.byType(TerminalView), findsOneWidget);

    await _away(tester);
    clock.value = clock.value.add(const Duration(seconds: 61));
    await _back(tester);
    expect(find.text('Terminal terkunci'), findsOneWidget);
    expect(find.byType(TerminalView), findsNothing);
    expect(phone.keyring.isOpen, isFalse);
    expect(phone.connector.links.single.isClosed, isFalse);

    phone.vault.failure = const KeyVaultFailure(KeyVaultError.cancelled);
    await tapOn(tester, find.text('Buka kunci'));
    expect(find.text('Terminal terkunci'), findsOneWidget);
    phone.vault.failure = null;
    await tapOn(tester, find.text('Buka kunci'));
    expect(find.byType(TerminalView), findsOneWidget);
  });

  testWidgets('a phone without screen lock is told why', (tester) async {
    await phone.addKey();
    await phone.addAccess('s1', _db);
    phone.vault.failure = const KeyVaultFailure(KeyVaultError.unavailable);
    await pump(tester);
    await tapOn(tester, find.text('Buka terminal'));
    expect(find.textContaining('butuh kunci layar HP'), findsOneWidget);
    expect(find.byType(TerminalView), findsNothing);
  });

  testWidgets('a protected key asks for its passphrase in the tab', (
    tester,
  ) async {
    await phone.addKey(fixture: 'ed25519_pass');
    await phone.addAccess('s1', _db);
    await pump(tester);
    await tapOn(tester, find.text('Buka terminal'));
    await tester.enterText(find.byType(TextField), 'salah');
    await tapOn(tester, find.text('Buka key'));
    expect(find.text('Passphrase salah'), findsOneWidget);
    await tester.enterText(find.byType(TextField), fixturePassphrase);
    await tapOn(tester, find.text('Buka key'));
    expect(find.byType(TerminalView), findsOneWidget);
  });

  testWidgets('login refused shows the public key to register', (tester) async {
    final key = await phone.addKey();
    (await phone.addAccess('s1', _db)).acceptedKeys = {};
    await pump(tester);
    await tapOn(tester, find.text('Buka terminal'));
    expect(find.text('Login ditolak'), findsOneWidget);
    expect(find.text(key.publicKey), findsOneWidget);
  });

  testWidgets('keys: import a file, refuse delete while used', (tester) async {
    await pump(
      tester,
      location: '/settings',
      more: [
        keyFilePickerProvider.overrideWithValue(
          () async => fixtureKey('ed25519'),
        ),
      ],
    );
    await tapOn(tester, find.text('Key terminal'));
    expect(find.text('Belum ada key terminal'), findsOneWidget);
    await tapOn(tester, find.text('Tambah key'));
    await tapOn(tester, find.text('Impor'));
    await tester.enterText(
      find.widgetWithText(TextField, 'Private key'),
      fixtureKey('ed25519.pub'),
    );
    await tapOn(tester, find.widgetWithText(FilledButton, 'Impor'));
    expect(find.textContaining('Ini public key'), findsOneWidget);
    await tapOn(tester, find.text('Pilih file'));
    await tapOn(tester, find.widgetWithText(FilledButton, 'Impor'));
    expect(find.text('Ed25519, belum dipakai'), findsOneWidget);
    await waitForSnackBar(tester);

    final id = (await phone.store.keys()).single.id;
    await phone.addAccess('s1', _db, keyId: id);
    await tapOn(tester, find.text('Ed25519, belum dipakai'));
    // The sheet read the servers before; deleting checks again.
    await tapOn(tester, find.text('Hapus key'));
    if (find.text('Hapus key ini?').evaluate().isNotEmpty) {
      await tester.tap(find.widgetWithText(TextButton, 'Hapus'));
      await tester.pumpAndSettle();
    }
    expect(find.text('Key masih dipakai'), findsOneWidget);
    expect(phone.vault.values, contains(id));
  });

  testWidgets('removing access keeps monitoring and the key', (tester) async {
    await phone.addKey();
    await phone.addAccess('s1', _db);
    await pump(tester);
    await _tapMiddle(tester, find.byTooltip('Menu akses terminal'));
    await tapOn(tester, find.text('Hapus akses terminal'));
    expect(find.textContaining('authorized_keys'), findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, 'Hapus'));
    await tester.pumpAndSettle();
    expect(find.text('Atur akses terminal'), findsOneWidget);
    expect(await phone.store.keys(), hasLength(1));
  });

  testWidgets('undo brings a deleted server back with its access', (
    tester,
  ) async {
    await phone.addKey();
    await phone.addAccess('s1', _db);
    await pump(tester);
    final kept = await phone.store.access('s1');
    await tapOn(tester, find.byTooltip('Menu'));
    await tapOn(tester, find.text('Hapus dari aplikasi'));
    // As the database does with the server row.
    await phone.store.deleteAccess('s1');
    await tester.tap(find.text('Urungkan'));
    await tester.pumpAndSettle();
    expect((await phone.store.access('s1'))?.username, kept!.username);
  });

  testWidgets('large text on a narrow phone does not overflow', (tester) async {
    await phone.addKey();
    await phone.addAccess('s1', _db);
    await pump(tester, size: narrowPhone, textScale: 2);
    await tapOn(tester, find.text('Buka terminal'));
    expect(find.byType(TerminalView), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
