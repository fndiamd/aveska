import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:path_provider/path_provider.dart';

import '../ssh/key_store.dart';

/// No SSH private key comes near this size.
const _maxBytes = 64 * 1024;

/// Lets the user pick a private key file and returns its text, or null when
/// cancelled. Throws [KeyImportFailure] for a file that is not text or far
/// too big.
///
/// Android and iOS hand over a copy in the app's temporary folder. It is
/// deleted right after reading; the user's own file is left alone.
Future<String?> pickKeyFile() async {
  final file = await openFile();
  if (file == null) return null;
  try {
    if (await file.length() > _maxBytes) {
      throw const KeyImportFailure(KeyImportError.unreadable);
    }
    return await file.readAsString();
  } on FormatException {
    throw const KeyImportFailure(KeyImportError.unreadable);
  } finally {
    await deleteTemporaryCopy(
      File(file.path),
      temporary: await getTemporaryDirectory(),
    );
  }
}

/// Deletes [file] only if it lies inside [temporary].
Future<void> deleteTemporaryCopy(
  File file, {
  required Directory temporary,
}) async {
  if (!await file.exists()) return;
  final path = await file.resolveSymbolicLinks();
  final root = await temporary.resolveSymbolicLinks();
  if (path.startsWith('$root${Platform.pathSeparator}')) await file.delete();
}
