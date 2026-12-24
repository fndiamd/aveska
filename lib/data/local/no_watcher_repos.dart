import '../models/watcher_misc.dart';
import '../models/watcher_state.dart';
import '../repos/repos.dart';

/// [AppRepo] without a watcher: Tahap 8 pairs one.
class NoWatcherAppRepo implements AppRepo {
  const NoWatcherAppRepo();

  @override
  Future<WatcherState?> state() async => null;
}

/// [AlertRepo] without a watcher: alerts come from the watcher (Tahap 8).
class NoWatcherAlertRepo implements AlertRepo {
  const NoWatcherAlertRepo();

  @override
  Future<List<Alert>> list() async => const [];

  @override
  Future<void> mute(String id, Duration duration) async {}
}
