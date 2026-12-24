import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'clock.dart';
import 'repos/fake/fake_backend.dart';
import 'repos/repos.dart';

/// Wiring for repositories. Tahap 5 runs entirely on sample data; later
/// stages override these with real implementations in main.dart.

final fakeBackendProvider = Provider<FakeBackend>((ref) => FakeBackend());

final clockProvider = Provider<Clock>(
  (ref) => ShiftedClock(FakeBackend.recordedAt),
);

/// True while screens show sample data, so they can say so.
final sampleDataProvider = Provider<bool>((ref) => true);

final workspaceRepoProvider = Provider<WorkspaceRepo>(
  (ref) => FakeWorkspaceRepo(ref.watch(fakeBackendProvider)),
);

final serverRepoProvider = Provider<ServerRepo>(
  (ref) => FakeServerRepo(ref.watch(fakeBackendProvider)),
);

final appRepoProvider = Provider<AppRepo>(
  (ref) => FakeAppRepo(ref.watch(fakeBackendProvider)),
);

final alertRepoProvider = Provider<AlertRepo>(
  (ref) => FakeAlertRepo(
    ref.watch(fakeBackendProvider),
    ref.watch(clockProvider).now,
  ),
);
