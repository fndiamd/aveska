# Terminal SSH

Terminal interaktif ke VPS dari aplikasi, dengan user dan key sendiri. Dokumen ini hanya ada di repo aplikasi: collector, watcher, dan user `aveska` tidak berubah.

## Batas

- Key monitoring tidak pernah dipakai untuk terminal, juga tidak sebagai cadangan. User `aveska` ditolak di form, dan impor key monitoring sebagai key terminal ditolak.
- Akses terminal opsional per server. Tanpa akses, server dipantau seperti biasa.
- Terminal memakai koneksi sendiri. Kegagalannya tampil di tab, tidak menyentuh polling monitoring.
- Tidak ada: login password, SFTP, port forwarding, snippet, jump host, sinkronisasi key, dan sesi yang bertahan lama di background.
- Satu-satunya teks yang diisi aplikasi adalah perintah pembaruan collector, tanpa Enter (`14-pembaruan-collector.md`).

## Data

Skema database versi 2 menambah dua tabel. Keduanya tidak dikirim ke watcher.

| Tabel | Isi |
|---|---|
| `ssh_keys` | Nama, tipe, public key, dan sidik jari |
| `terminal_credentials` | Host, port, user, key, dan host key yang disetujui, satu baris per server. Ikut terhapus bersama servernya |

Private key ada di penyimpanan aman HP dengan namespace `aveska_terminal_keys`, terpisah dari key monitoring. Satu entri per key berisi PEM persis seperti diimpor, jadi key ber-passphrase tetap terenkripsi. Passphrase ikut disimpan di entri itu hanya kalau dipilih. Spec menyarankan dua entri; satu entri dipilih supaya Android dan iOS cukup meminta satu kali buka kunci.

- **Android**: key Keystore mewajibkan autentikasi untuk setiap pembacaan. Android 11 ke atas menerima biometrik kuat atau PIN. Android 9 dan 10 hanya menerima biometrik. Android 8 ke bawah tidak didukung.
- **iOS**: item Keychain dengan `userPresence`, hanya di perangkat ini, tanpa iCloud.
- HP tanpa kunci layar tidak bisa menyimpan atau membuka key terminal.
- Menambah sidik jari baru bisa membuat key Android tidak terbaca. Pakai **Key tidak bisa dibuka lagi?** di layar Key terminal, lalu impor atau buat key baru. Alamat dan user setiap server tetap tersimpan.

Key yang sudah dibuka hanya ada di memori selama ada tab. Referensinya dilepas saat tab terakhir ditutup atau terminal terkunci. Dart tidak bisa menjamin isi memori langsung ditimpa.

## Koneksi

Urutan: buka kunci, hubungkan (batas 15 detik), cocokkan host key, login, PTY `xterm-256color`, shell.

- Koneksi pertama berhenti sebelum login dan menampilkan sidik jari. Host key disimpan setelah disetujui.
- Host key berubah: koneksi diblokir. Penggantian hanya lewat form akses terminal, setelah mencentang bahwa sidik jarinya sudah dicocokkan.
- Mengganti host atau port membatalkan host key yang tersimpan.
- Program di server tidak bisa menulis atau membaca clipboard HP.

Paling banyak 3 tab (`maxTerminalTabs`), masing-masing dengan scrollback 5.000 baris di memori. Setelah 60 detik di background, terminal tertutup kunci. Tab yang putus tidak disambungkan otomatis.

## Persiapan server

Dikerjakan sendiri oleh pemilik server, bukan oleh aplikasi:

1. Pakai user login biasa, bukan `aveska`. Biarkan sudo tetap meminta password.
2. Tambahkan public key sebagai satu baris di `~/.ssh/authorized_keys` milik user itu.
3. Opsional, batasi ke jaringan Tailscale:

```
from="100.64.0.0/10,fd7a:115c:a1e0::/48" ssh-ed25519 AAAA... aveska-terminal
```

Menghapus key di aplikasi tidak menghapus public key di server. Hapus barisnya sendiri.

## Tinjauan keamanan

Tambahan untuk tabel di `10-tinjauan-keamanan.md`.

| Input atau rahasia | Pemeriksaan | Tes |
|---|---|---|
| Private key terminal | Hanya di penyimpanan aman; tidak ada di database, log, atau data untuk watcher | `test/security/private_key_test.dart` |
| Passphrase | Hanya disimpan kalau dipilih; field dikosongkan setelah dipakai | `test/terminal/terminal_keys_test.dart` |
| File key yang dipilih | Maksimal 64 KiB; salinan sementara di cache aplikasi langsung dihapus | `test/terminal/terminal_keys_test.dart` |
| Host key | Ditolak sebelum login kalau belum disetujui atau berubah | `test/integration/terminal_sshd_test.dart` |
| Teks yang ditempel | Beberapa baris atau karakter kontrol ditampilkan dulu untuk disetujui | `test/flows/terminal_flow_test.dart` |
| Layar terminal | `FLAG_SECURE` di Android; isi ditutup di app switcher iOS | Cek di HP |

**Risiko yang diterima.** Siapa pun yang memegang HP terbuka dan lolos kunci layar mendapat shell sebagai user itu. Kalau HP hilang, hapus public key-nya dari `authorized_keys` di setiap server.

## Cek di HP

Yang tidak bisa dibuktikan tes otomatis. Lakukan di Android, dan di iOS kalau nanti dirilis.

| # | Langkah | Lolos kalau |
|---|---|---|
| T1 | Buat key, daftarkan di VPS percobaan, tes koneksi, buka terminal | HP meminta sidik jari atau PIN, lalu shell terbuka |
| T2 | Batalkan permintaan sidik jari | Terminal tidak terbuka, dan bisa dicoba lagi |
| T3 | Matikan kunci layar HP, lalu buka terminal | Ditolak dengan penjelasan |
| T4 | Tambah sidik jari baru, lalu buka terminal | Terbuka, atau ada petunjuk mengganti key. Monitoring tetap jalan |
| T5 | `htop`, `nano`, dan `vim`; putar HP; buka dan tutup keyboard | Tampilan mengikuti ukuran layar |
| T6 | Ketik, hapus, dan pakai Ctrl dengan keyboard HP yang dipakai sehari-hari | Semua karakter sampai dengan benar |
| T7 | Tinggalkan aplikasi 2 menit, lalu kembali | Terminal terkunci. Tab yang putus bertanda Terputus |
| T8 | Lihat daftar aplikasi terbaru saat terminal terbuka | Isi terminal tidak terlihat |
