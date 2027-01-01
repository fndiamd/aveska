# aveska

Aplikasi Android untuk memantau VPS dan aplikasi web pribadi. Aplikasi membaca collector di setiap VPS langsung lewat SSH, mengatur watcher, dan menerima alert lewat push. Collector dan watcher (Go) ada di repo [aveska-collector](https://github.com/fndiamd/aveska-collector).

Status: **0.3.0**, Tahap 10 (uji lapangan).

| Fitur | Butuh |
|---|---|
| Resource, service, log, dan error app setiap VPS | Collector di VPS dan SSH key HP |
| Kondisi terakhir saat VPS mati, uptime app, alert | Watcher |
| Notifikasi di HP | Watcher dan APK yang dibangun dengan Firebase |
| Terminal SSH, maksimal 3 tab | User dan key sendiri di VPS ([docs/13-terminal.md](docs/13-terminal.md)) |
| Pemberitahuan dan pembaruan collector lewat terminal | Internet di HP; akses terminal untuk mengisi perintahnya ([docs/14-pembaruan-collector.md](docs/14-pembaruan-collector.md)) |

Private key SSH dibuat atau diimpor di HP dan disimpan di penyimpanan aman Android. Key itu tidak pernah dikirim ke mana pun.

## Mulai

### Kebutuhan

| Alat | Versi |
|---|---|
| Flutter | 3.50 (Dart `^3.14.3`, lihat `pubspec.yaml`) |
| Android SDK | Platform 36 dan build-tools |
| JDK | 17 |

`flutter doctor` harus hijau untuk bagian Android.

### Jalankan

```
git clone https://github.com/fndiamd/aveska.git
cd aveska
flutter pub get
flutter run --dart-define=AVESKA_SAMPLE=true     # data contoh, tanpa server
flutter run                                      # data sungguhan lewat SSH dan watcher
```

`AVESKA_SAMPLE=true` memakai data palsu dari `assets/fake/`. Cocok untuk melihat semua layar tanpa VPS.

## Pengaturan build

Kedua file di bawah opsional dan tidak pernah di-commit (`.gitignore` sudah mengecualikannya). Tanpa keduanya, aplikasi tetap terbangun: tanpa push, dan ditandatangani key debug.

### Firebase (push)

Ikuti langkah 1-3 di [docs/09-panduan-firebase.md](docs/09-panduan-firebase.md) untuk mendapat `google-services.json` aplikasi `id.aveska.app`, lalu:

```
dart run tool/firebase_env.dart <path>\google-services.json
```

Perintah ini menulis `firebase.local.json` berisi empat nilai yang dibaca aplikasi saat build. `google-services.json` tidak perlu disalin ke `android/app`.

### Keystore rilis

`android/app/build.gradle.kts` membaca `android/key.properties`:

```
storeFile=C:/Users/<kamu>/.aveska/aveska-upload.jks
keyAlias=upload
storePassword=...
keyPassword=...
```

Buat keystore sekali dengan `keytool -genkeypair -keystore aveska-upload.jks -storetype PKCS12 -alias upload -keyalg RSA -keysize 4096 -validity 10000`. Simpan di luar repo dan cadangkan di dua tempat. Kalau keystore hilang, versi baru tidak bisa dipasang di atas versi lama. Detail ada di [docs/12-rilis-apk.md](docs/12-rilis-apk.md).

## Build APK

```
flutter build apk --release --dart-define-from-file=firebase.local.json    # dengan push
flutter build apk --release                                                # tanpa push
```

Hasilnya `build/app/outputs/flutter-apk/app-release.apk`. Cek tanda tangannya:

```
<android-sdk>/build-tools/<versi>/apksigner verify --print-certs build/app/outputs/flutter-apk/app-release.apk
```

Naikkan `version` di `pubspec.yaml` (misalnya `0.3.0+2` menjadi `0.3.1+3`) sebelum membagikan APK baru. Android menolak `versionCode` yang tidak naik.

APK yang dulu ditandatangani key debug tidak bisa ditimpa APK rilis. Uninstall sekali, lalu ikuti bagian Pindah dari APK debug di [docs/12-rilis-apk.md](docs/12-rilis-apk.md).

## Pasang dan hubungkan ke VPS

1. **Pasang APK** di HP. Izinkan pemasangan dari sumber ini saat Android bertanya.
2. **Buat key:** Setelan → SSH key → Buat key khusus HP ini. Salin public key-nya. Bisa juga impor key OpenSSH yang sudah ada.
3. **Pasang collector di VPS** dengan public key tadi:

   ```
   sudo ./aveska-linux-amd64 install --key "ssh-ed25519 AAAA... hp-saya"
   ```

   Cara mengunduh binary, mengecek `SHA256SUMS`, memperbarui, dan menghapus ada di [docs/11-panduan-collector.md](docs/11-panduan-collector.md).
4. **Tambah VPS** di aplikasi: alamat (IP publik atau Tailscale), port SSH, dan user `aveska`. Cocokkan sidik jari host dengan perintah `ssh-keygen -lf ...` yang ditampilkan. Data tampil sekitar 1 menit setelah collector terpasang.
5. **Pasang watcher** (opsional, untuk alert) di VPS kedua dengan Caddy dan Telegram: [docs/07-panduan-watcher.md](docs/07-panduan-watcher.md). Lalu jalankan `sudo aveska-watcher pair` di VPS watcher, dan isi Setelan → Pasang watcher di aplikasi dengan alamat `https://` dan kode 6 angka itu.
6. **Hubungkan VPS ke watcher:** detail VPS → Hubungkan ke watcher, lalu jalankan perintah `sudo aveska watcher add ... --token-stdin` yang ditampilkan di VPS itu.
7. **Push** (opsional): pasang service account di VPS watcher (langkah 5-6 di [docs/09-panduan-firebase.md](docs/09-panduan-firebase.md)), nyalakan Setelan → Notifikasi HP, lalu ketuk Kirim notifikasi uji.

Panduan menyeluruh untuk collector dan watcher ada di README [aveska-collector](https://github.com/fndiamd/aveska-collector#mulai-dari-nol).

## Pengembangan

### Cek sebelum commit

```
dart format --set-exit-if-changed .
flutter analyze
flutter test
```

CI menjalankan ketiganya, ditambah job `sshd`, yang menguji SSH sungguhan ke collector rilis di container. Golden test dibuat di Windows (`flutter test --update-goldens --tags golden`) dan dilewati di CI Linux.

### Aturan tampilan

- Nilai visual hanya dari `lib/theme/aveska_tokens.dart`.
- `design/index.html` adalah acuan tampilan dan alur.
- Setiap layar punya keadaan loading, kosong, error, dan offline dengan data terakhir.

### Token desain

Ubah token di `design/index.html` (blok `tokens:start` sampai `tokens:end`), lalu:

```
python design/export_tokens.py
```

Script menulis `design/tokens.json` dan `lib/theme/aveska_tokens.dart`.

### Kontrak data

`contracts/` dan `docs/` adalah salinan dari aveska-collector. Perubahan bentuk JSON dimulai di sana, lalu disalin ke sini, lalu Dart menyesuaikan.

## Isi folder

```
lib/data/                 model, repo SSH dan watcher, database lokal (drift), push
lib/features/             layar per fitur
lib/theme/                token desain dan tema
lib/widgets/              widget bersama
assets/fake/              data contoh untuk AVESKA_SAMPLE
tool/firebase_env.dart    google-services.json → firebase.local.json
design/                   prototipe HTML, ikon, dan tokens.json
contracts/                salinan contoh JSON dari aveska-collector, dipakai tes Dart
docs/                     salinan rancangan dan panduan dari aveska-collector
test/                     tes unit, widget, alur, dan golden
```
