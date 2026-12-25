import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'clock.dart';
import 'repos/fake/fake_backend.dart';
import 'repos/repos.dart';
import 'ssh/key_checks.dart';
import 'ssh/key_store.dart';

/// Wiring for repositories. The defaults run on sample data, which tests
/// rely on; main.dart overrides them with the real implementations from
/// real_wiring.dart unless the app is built with AVESKA_SAMPLE=true.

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

/// The phone's SSH keys. Sample data uses a fixed key made from a constant
/// seed: it is public and signs in nowhere.
final keyStoreProvider = Provider<KeyStore>(
  (ref) => MemoryKeyStore.withKey(
    generateEd25519(comment: 'hp-contoh', seed: List.filled(32, 7)),
  ),
);

/// Progress of a key change.
final keyCheckStoreProvider = Provider<KeyCheckStore>(
  (ref) => MemoryKeyCheckStore(),
);

final watcherRepoProvider = Provider<WatcherRepo>(
  (ref) => FakeWatcherRepo(ref.watch(fakeBackendProvider)),
);

/// SSH connections to close and retry. Null in sample-data mode.
final connectionControlProvider = Provider<ConnectionControl?>((ref) => null);
