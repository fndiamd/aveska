import 'dart:io';

import 'package:aveska/data/collector_update.dart';

/// Prints the update command for a version, so CI runs exactly what the app
/// types: `dart run tool/print_update_command.dart 0.4.0`.
void main(List<String> args) {
  final release = CollectorRelease.tryParse(args.single);
  if (release == null) exit(64);
  stdout.writeln(collectorUpdateCommand(release));
}
