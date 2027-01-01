import 'package:aveska/data/models/snapshot.dart';
import 'package:aveska/features/server_detail/packages_section.dart';
import 'package:flutter_test/flutter_test.dart';

final _now = DateTime(2026, 12, 24, 12);

Packages _p({
  int upgradable = 0,
  int security = 0,
  Duration? listsAge = const Duration(hours: 3),
}) => Packages(
  checkedAt: _now,
  listsUpdatedAt: listsAge == null ? null : _now.subtract(listsAge),
  upgradable: upgradable,
  security: security,
  securityNames: const [],
  rebootRequired: false,
  rebootPackages: const [],
);

void main() {
  test('summary', () {
    expect(
      updatesSummary(_p(upgradable: 12, security: 3)),
      '3 update keamanan, 12 total',
    );
    expect(
      updatesSummary(_p(upgradable: 12)),
      '12 update, tidak ada update keamanan',
    );
    expect(updatesSummary(_p()), 'Semua paket sudah terbaru');
    expect(
      updatesSummary(_p(listsAge: null)),
      'Jumlah update belum diketahui',
      reason: 'zero updates without lists says nothing',
    );
  });

  test('warns about lists older than 7 days or never fetched', () {
    expect(listsWarning(_p(listsAge: const Duration(days: 7)), _now), isNull);
    expect(
      listsWarning(_p(listsAge: const Duration(days: 9)), _now),
      'Daftar paket belum diperbarui sejak 15 Des 2026',
    );
    expect(
      listsWarning(_p(listsAge: null), _now),
      'Daftar paket belum pernah diambil',
    );
  });
}
