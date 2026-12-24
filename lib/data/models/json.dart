/// Small helpers for reading contract JSON. Every contract document carries
/// `"v": 1`; readers reject other versions so a newer collector or watcher
/// fails loudly instead of being misread.
typedef Json = Map<String, dynamic>;

const contractVersion = 1;

class ContractException implements Exception {
  ContractException(this.message);

  final String message;

  @override
  String toString() => 'ContractException: $message';
}

void checkVersion(Json json) {
  final v = json['v'];
  if (v != contractVersion) {
    throw ContractException('versi kontrak $v tidak didukung');
  }
}

double toDouble(Object? v) => (v as num).toDouble();

double? toDoubleOrNull(Object? v) => (v as num?)?.toDouble();

/// Unix seconds (UTC) to [DateTime].
DateTime fromUnix(Object? v) =>
    DateTime.fromMillisecondsSinceEpoch((v as int) * 1000, isUtc: true);

DateTime? fromUnixOrNull(Object? v) => v == null ? null : fromUnix(v);

List<T> listOf<T>(Object? v, T Function(Json) read) =>
    (v as List<dynamic>).map((e) => read(e as Json)).toList(growable: false);
