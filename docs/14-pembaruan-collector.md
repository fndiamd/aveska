# Pembaruan collector dari aplikasi

Tahap 14. Aplikasi memberi tahu kalau ada collector yang lebih baru dan mengisi perintah pembaruannya di terminal. Dokumen ini hanya ada di repo aplikasi: collector dan watcher tidak berubah, dan collector tetap read-only.

## Batas

- Aplikasi tidak pernah menjalankan perintah. Perintah diketik di terminal tanpa Enter; pengguna yang menekan Enter dan mengisi password sudo.
- Perintah hanya lewat akses terminal, dengan user dan key milik pengguna. Key monitoring tidak dipakai.
- Password sudo diketik langsung di terminal dan tidak disimpan aplikasi.
- Watcher belum termasuk, karena aplikasi belum bisa mengetahui versinya.

## Alur

1. Saat detail VPS dibuka, aplikasi membaca rilis terbaru dari `api.github.com/repos/fndiamd/aveska-collector/releases/latest`, paling sering sekali sehari. Hasilnya disimpan di database lokal. Kegagalan dicoba lagi setelah 1 jam dan tidak ditampilkan.
2. Kalau VPS terjangkau dan versinya lebih lama, bagian **Collector** muncul di detail VPS. Versi pengembangan seperti `0.0.0-dev` tidak dibandingkan.
3. Ketuk untuk melihat nama VPS, versi lama dan baru, dan perintah lengkapnya.
4. **Buka di terminal** membuka tab baru dan mengetik perintah setelah shell diam 0,8 detik. Tab yang sudah terbuka tidak dipakai, karena mungkin sedang menjalankan program lain.
5. VPS tanpa akses terminal hanya mendapat tombol **Salin**.

## Perintah

Dibuat oleh `collectorUpdateCommand` di `lib/data/collector_update.dart`. Lihat isinya dengan `dart run tool/print_update_command.dart 0.4.0`.

- Satu baris, karena baris berikutnya bisa terbaca sebagai password sudo.
- `set -e` menghentikan proses sebelum `install` kalau unduhan atau checksum gagal.
- Folder sementara dihapus saat selesai.
- Butuh `curl`, `sudo`, dan `dpkg` di server.

## Tinjauan keamanan

| Input | Pemeriksaan | Tes |
|---|---|---|
| `tag_name` dari GitHub | Harus `v` dan tiga angka. Selain itu diabaikan, jadi teks asing tidak bisa masuk ke perintah | `test/local/collector_update_test.dart` |
| Permintaan ke GitHub | Tanpa data VPS, akun, atau token | `test/local/collector_update_test.dart` |
| Perintah di terminal | Tidak memuat baris baru, diketik sekali | `test/flows/collector_update_test.dart` |
| Binary yang diunduh | HTTPS dan `SHA256SUMS` dari rilis yang sama | `test/integration/update_command.sh` |

**Risiko yang diterima.** `SHA256SUMS` melindungi dari unduhan yang rusak, bukan dari akun GitHub yang dibobol.

## Selesai kalau

- [x] Pemberitahuan hanya muncul untuk versi yang lebih lama, dan kegagalan cek tidak mengganggu monitoring
- [x] Perintah terisi di terminal tanpa Enter, sekali, termasuk setelah sambung ulang
- [ ] Perintah dari aplikasi memperbarui collector v0.3.0 ke v0.4.0 di container, dan checksum yang salah ditolak (`test/integration/update_command.sh`, menunggu CI)
- [ ] Dicoba di HP dan VPS sendiri, termasuk mengisi password sudo
