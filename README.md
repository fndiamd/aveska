# aveska

Aplikasi Flutter untuk memantau VPS dan aplikasi web pribadi. Collector dan watcher (Go) ada di repo [aveska-collector](https://github.com/fndiamd/aveska-collector).

Status: **Tahap 0**. Kerangka proyek dan token desain.

## Isi folder

```
CLAUDE.md                 aturan proyek, dibaca otomatis oleh Claude Code
lib/theme/aveska_tokens.dart  token desain, dibuat oleh design/export_tokens.py
design/                   prototipe HTML (acuan tampilan dan alur) dan tokens.json
contracts/                salinan contoh JSON dari aveska-collector, dipakai tes Dart
docs/                     salinan rancangan dari aveska-collector
```

## Cek

```
dart format --set-exit-if-changed .
flutter analyze
flutter test
```

## Token desain

Ubah token di `design/index.html` (blok `tokens:start` sampai `tokens:end`), lalu:

```
python design/export_tokens.py
```

Script menulis `design/tokens.json` dan `lib/theme/aveska_tokens.dart`.
