import 'package:flutter_test/flutter_test.dart';
import 'package:aveska/widgets/app_sheet.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/harness.dart';

Finder _field(String label) => find.widgetWithText(TextFormField, label);

void main() {
  testWidgets('add a VPS from start to saved', (tester) async {
    await pumpApp(tester);
    await tapOn(tester, find.byTooltip('Tambah VPS atau app'));
    await tapOn(tester, find.widgetWithText(ChoiceTile, 'VPS'));

    // 1. Connection mode.
    expect(find.text('Bagaimana HP ini terhubung?'), findsOneWidget);
    await tapOn(tester, find.text('Tailscale'));
    await tapOn(tester, find.text('Lanjut'));

    // 2. Details, with validation.
    expect(find.text('Di mana servernya?'), findsOneWidget);
    await tapOn(tester, find.text('Lanjut'));
    expect(find.text('Isi nama VPS.'), findsOneWidget);
    expect(find.text('Isi alamat server.'), findsOneWidget);
    await tester.enterText(_field('Nama'), 'web-prod-2');
    await tester.enterText(_field('IP Tailscale'), '100.64.0.30');
    await tester.enterText(_field('Port'), '70000');
    await tapOn(tester, find.text('Lanjut'));
    expect(find.text('Port harus antara 1 dan 65535.'), findsOneWidget);
    await tester.enterText(_field('Port'), '22');
    await tapOn(tester, find.text('Lanjut'));

    // 3. Collector not installed yet.
    expect(find.text('Collector sudah terpasang?'), findsOneWidget);
    await tapOn(tester, find.text('Lanjut'));

    // 4. Install commands with the phone's public key.
    expect(find.text('Pasang collector'), findsOneWidget);
    expect(find.textContaining('aveska install --key'), findsOneWidget);
    expect(find.text('Salin'), findsNWidgets(2));
    expect(find.text('Bagikan'), findsNWidgets(2));
    await tapOn(tester, find.text('Tes koneksi'));

    // 5. Fingerprint, then save.
    expect(find.text('Terhubung'), findsOneWidget);
    expect(find.text('SHA256:CONTOH-SIDIK-JARI-SERVER'), findsOneWidget);
    await tapOn(tester, find.text('Cocok, simpan'));

    expect(find.text('web-prod-2'), findsOneWidget);
    expect(find.text('Tailscale, 100.64.0.30'), findsOneWidget);
    expect(find.text('VPS disimpan'), findsOneWidget);

    await tester.tap(find.byTooltip('Kembali'));
    await tester.pumpAndSettle();
    expect(find.text('4 VPS, 2 app'), findsOneWidget);
  });

  testWidgets('existing collector only needs the key added', (tester) async {
    await pumpApp(tester);
    await tapOn(tester, find.byTooltip('Tambah VPS atau app'));
    await tapOn(tester, find.widgetWithText(ChoiceTile, 'VPS'));
    await tapOn(tester, find.text('Lanjut'));
    await tester.enterText(_field('Nama'), 'bersama-1');
    await tester.enterText(_field('IP atau domain'), '203.0.113.40');
    await tapOn(tester, find.text('Lanjut'));
    await tapOn(tester, find.text('Sudah ada'));
    await tapOn(tester, find.text('Lanjut'));
    expect(find.text('Daftarkan key HP ini'), findsOneWidget);
    expect(find.textContaining('sudo aveska key add'), findsOneWidget);
  });

  testWidgets('add an app linked to its collector app', (tester) async {
    await pumpApp(tester);
    await tapOn(tester, find.byTooltip('Tambah VPS atau app'));
    await tapOn(tester, find.widgetWithText(ChoiceTile, 'App atau website'));

    await tester.enterText(_field('Nama'), 'Portal berita');
    await tester.enterText(_field('URL'), 'ftp://berita');
    await tapOn(tester, find.text('Simpan app'));
    expect(
      find.text('URL harus diawali http:// atau https://.'),
      findsOneWidget,
    );
    await tester.enterText(_field('URL'), 'https://berita.example.com/');

    await tapOn(tester, find.text('Tanpa VPS'));
    await tapOn(tester, find.text('queue-1').last);
    expect(find.text('Nama app di collector'), findsOneWidget);
    await tapOn(tester, find.text('Tidak dihubungkan'));
    await tapOn(tester, find.text('api-rekomendasi').last);
    await tapOn(tester, find.text('Simpan app'));

    expect(find.text('Portal berita'), findsOneWidget);
    expect(find.text('https://berita.example.com/up'), findsOneWidget);
    expect(find.text('App disimpan'), findsOneWidget);
  });

  testWidgets('create, rename and delete a workspace with undo', (
    tester,
  ) async {
    await pumpApp(tester);
    await tapOn(tester, find.text('Kerjaan utama'));
    await tapOn(tester, find.text('Tambah workspace'));
    await tester.enterText(_field('Nama'), 'Client B');
    await tapOn(tester, find.text('Simpan'));
    expect(find.text('Client B'), findsOneWidget);
    expect(find.text('Workspace masih kosong'), findsOneWidget);
    await waitForSnackBar(tester);

    await tapOn(tester, find.text('Client B'));
    await tapOn(tester, find.byTooltip('Ubah Client A'));
    await tester.enterText(_field('Nama'), 'Client A2');
    await tapOn(tester, find.text('Simpan'));
    await waitForSnackBar(tester);

    await tapOn(tester, find.text('Client B'));
    await tapOn(tester, find.byTooltip('Ubah Client A2'));
    await tapOn(tester, find.text('Hapus'));
    expect(find.text('Workspace dihapus'), findsOneWidget);
    await tapOn(tester, find.text('Client B'));
    expect(find.text('Client A2'), findsNothing);
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();

    await tapOn(tester, find.text('Urungkan'));
    await tapOn(tester, find.text('Client B'));
    expect(find.text('Client A2'), findsOneWidget);
  });

  testWidgets('wizard and forms at 360 wide and 200% text', (tester) async {
    await pumpApp(tester, size: narrowPhone, textScale: 2);
    await tapOn(tester, find.byTooltip('Tambah VPS atau app'));
    await tapOn(tester, find.widgetWithText(ChoiceTile, 'VPS'));
    await tapOn(tester, find.text('Lanjut'));
    await tester.enterText(_field('Nama'), 'server-dengan-nama-panjang');
    await tester.enterText(_field('IP atau domain'), '203.0.113.30');
    await tapOn(tester, find.text('Lanjut'));
    await tapOn(tester, find.text('Lanjut'));
    expect(find.text('Pasang collector'), findsOneWidget);
    await tapOn(tester, find.text('Tes koneksi'));
    expect(find.text('Cocok, simpan'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tapOn(tester, find.byTooltip('Tutup'));

    await tapOn(tester, find.byTooltip('Tambah VPS atau app'));
    await tapOn(tester, find.widgetWithText(ChoiceTile, 'App atau website'));
    expect(find.text('Simpan app'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
