# Aturan proyek aveska (aplikasi Flutter)

Monitoring VPS dan aplikasi web untuk pemakaian pribadi. Repo ini hanya berisi aplikasi Flutter (Android dulu, tetap siap iOS). Collector dan watcher ada di repo `aveska-collector` (WSL: `~/projects/aveska-collector`). Baca `docs/01-arsitektur.md` sebelum mengubah arsitektur dan `docs/06-tahapan.md` untuk tahap yang sedang dikerjakan.

## Batasan produk

- Collector murni monitoring dan read-only. Jangan menambah AI, restart service, atau eksekusi perintah dari jauh.
- Sebut program di VPS sebagai **collector**, bukan agent.
- Tidak ada fitur berbagi, undangan, atau peran anggota. Setiap orang memakai aplikasi, SSH key, dan watcher sendiri.
- Satu VPS boleh dipantau beberapa orang: collector mendukung banyak key dan banyak watcher.
- SSH key adalah mode koneksi utama. Tailscale opsional dan tetap memakai SSH key.
- Jam tenang mati secara default.
- Bukan project manager atau task manager.

## Struktur repo

```
lib/        kode aplikasi, struktur di docs/05-mobile-app.md
lib/theme/  aveska_tokens.dart (dibuat oleh design/export_tokens.py) dan tema
test/       tes widget dan model
contracts/  salinan contoh JSON dari aveska-collector, dipakai tes Dart
design/     prototipe, token, dan script ekspor
docs/       salinan rancangan dari aveska-collector
```

Sumber utama `contracts/` dan `docs/` ada di `aveska-collector`. Jangan mengubah bentuk JSON di sini lebih dulu; ubah di sana, lalu salin ke sini.

## Cara kerja

- Kerjakan hanya tahap yang diminta. Sampaikan rencana singkat sebelum menulis kode.
- Perubahan bentuk JSON dimulai dari `contracts/` dan `docs/02-kontrak-data.md`, lalu Go, lalu Dart.
- Cek versi stabil dan dokumentasi library sebelum memasangnya. Jangan menebak API.
- Tulis tes bersama kodenya. Jangan melemahkan tes supaya lolos.
- Jangan menjalankan installer di laptop ini. Pakai container atau VPS percobaan.
- Jangan menyentuh konfigurasi SSH atau firewall server tanpa persetujuan eksplisit.
- Kode dan nama variabel dalam bahasa Inggris. Teks aplikasi dalam bahasa Indonesia.
- Pesan commit dan deskripsi PR tidak boleh memuat baris `Co-Authored-By` atau atribusi Claude/AI lainnya.

## Flutter

- Nilai visual hanya dari `lib/theme/aveska_tokens.dart`. Jangan menulis warna atau jarak langsung di widget.
- `design/index.html` adalah acuan tampilan dan alur.
- Kartu resource selalu selebar layar. Tepi layar 24, padding kartu 16, antar kartu 16, antar bagian 32.
- Status selalu ikon dan teks, tidak hanya warna. Area sentuh minimal 48.
- Setiap layar punya keadaan loading, kosong, error, dan offline dengan data terakhir.
- Jalankan Flutter di Windows (dari WSL: `cmd.exe /c flutter ...` dengan direktori kerja `/mnt/d/Code/aveska`).
- Selesai berarti lolos: `dart format --set-exit-if-changed .`, `flutter analyze`, `flutter test`.

## Keamanan

- Private key hanya di penyimpanan aman HP. Jangan pernah dikirim, dicatat di log, atau disimpan di watcher.
- Tolak koneksi SSH saat host key berubah.
- Jangan commit `.env`, `google-services.json`, `GoogleService-Info.plist`, service account, keystore, IP asli, atau data client.
- Sensor token, email, dan password dari pesan error sebelum disimpan.
