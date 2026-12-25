// Turns google-services.json from the Firebase console into
// firebase.local.json for `flutter build apk --dart-define-from-file`.
// See docs/09-panduan-firebase.md.
//
//   dart run tool/firebase_env.dart <path to google-services.json>
import 'dart:convert';
import 'dart:io';

const packageName = 'id.aveska.app';

void main(List<String> args) {
  if (args.length != 1) {
    stderr.writeln(
      'Pakai: dart run tool/firebase_env.dart <google-services.json>',
    );
    exit(2);
  }
  final Map<String, dynamic> json;
  try {
    json = jsonDecode(
      File(args.single).readAsStringSync(),
    ) as Map<String, dynamic>;
  } on Object catch (e) {
    stderr.writeln('Tidak bisa membaca ${args.single}: $e');
    exit(1);
  }
  final Map<String, String> out;
  try {
    out = firebaseEnv(json);
  } on FormatException catch (e) {
    stderr.writeln(e.message);
    exit(1);
  }
  File(
    'firebase.local.json',
  ).writeAsStringSync('${const JsonEncoder.withIndent('  ').convert(out)}\n');
  stdout.writeln(
    'firebase.local.json ditulis untuk proyek ${out['FIREBASE_PROJECT_ID']}.\n'
    'Bangun APK: flutter build apk --release --dart-define-from-file=firebase.local.json',
  );
}

/// The four values the app reads with String.fromEnvironment. Throws
/// [FormatException] when the file lacks the Android app or a value.
Map<String, String> firebaseEnv(Map<String, dynamic> json) {
  final project = json['project_info'] as Map<String, dynamic>?;
  final clients = (json['client'] as List?)?.cast<Map<String, dynamic>>() ?? [];
  final client = clients.where((c) {
    final info = (c['client_info'] as Map?)?['android_client_info'] as Map?;
    return info?['package_name'] == packageName;
  }).firstOrNull;
  if (project == null || client == null) {
    throw const FormatException(
      'File ini tidak memuat aplikasi Android $packageName. '
      'Tambahkan aplikasi dengan package name itu di Firebase console.',
    );
  }
  final keys = (client['api_key'] as List?)?.cast<Map<String, dynamic>>() ?? [];
  final out = {
    'FIREBASE_API_KEY': keys.isEmpty ? null : keys.first['current_key'],
    'FIREBASE_APP_ID': (client['client_info'] as Map)['mobilesdk_app_id'],
    'FIREBASE_SENDER_ID': project['project_number'],
    'FIREBASE_PROJECT_ID': project['project_id'],
  };
  final missing = [
    for (final e in out.entries)
      if (e.value is! String || (e.value as String).isEmpty) e.key,
  ];
  if (missing.isNotEmpty) {
    throw FormatException(
      'Nilai kosong di google-services.json: ${missing.join(', ')}',
    );
  }
  return out.cast<String, String>();
}
