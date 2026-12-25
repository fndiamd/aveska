import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../local/database.dart';
import '../models/config.dart';
import '../models/json.dart';
import '../models/watcher_misc.dart';
import '../models/watcher_state.dart';
import '../repos/repos.dart';
import '../ssh/key_store.dart';
import 'watcher_client.dart';
import 'watcher_link.dart';

/// The local config as the sync sees it. [DbWorkspaceRepo] implements it.
abstract interface class ConfigStore {
  Future<MonitorConfig> load();

  /// Writes [config] in place of the local one, as when another phone
  /// changed it. Servers that leave lose their pinned host key.
  Future<void> replace(MonitorConfig config);
}

/// A change to the config, kept until the watcher has it so it can be
/// applied again on top of a newer config after a 409.
typedef ConfigEdit = MonitorConfig Function(MonitorConfig);

/// Where the link and the phone token live, and how a client is made.
class WatcherSession {
  WatcherSession({
    required this.db,
    required this.vault,
    http.Client Function()? httpClient,
    DateTime Function()? now,
  }) : _httpClient = httpClient ?? http.Client.new,
       now = now ?? DateTime.now;

  static const _linkSetting = 'watcher';
  static const _stateSetting = 'watcher.state';
  static const _tokenName = 'watcher.token';

  final AppDatabase db;
  final SecretVault vault;
  final http.Client Function() _httpClient;
  final DateTime Function() now;

  Future<WatcherLink?> link() async {
    final text = await db.setting(_linkSetting);
    return text == null ? null : WatcherLink.fromJson(jsonDecode(text) as Json);
  }

  Future<void> saveLink(WatcherLink link) =>
      db.putSetting(_linkSetting, jsonEncode(link.toJson()));

  Future<void> saveToken(String token) => vault.write(_tokenName, token);

  Future<void> forget() async {
    await vault.delete(_tokenName);
    await (db.delete(
      db.settings,
    )..where((t) => t.name.isIn([_linkSetting, _stateSetting]))).go();
  }

  Future<String?> cachedState() => db.setting(_stateSetting);

  Future<void> cacheState(String text) => db.putSetting(_stateSetting, text);

  WatcherClient client(Uri base, {String? token}) =>
      WatcherClient(base: base, token: token, client: _httpClient());

  /// A client for the paired watcher, or null without one. The caller
  /// closes it.
  Future<(WatcherLink, WatcherClient)?> open() async {
    final l = await link();
    if (l == null) return null;
    final token = await vault.read(_tokenName);
    if (token == null) return null;
    return (l, client(l.base, token: token));
  }

  /// Runs [fn] with the paired watcher's client. Marks the link revoked
  /// when the watcher rejects the token. Returns null without a watcher.
  Future<T?> use<T>(
    Future<T> Function(WatcherLink link, WatcherClient client) fn,
  ) async {
    final opened = await open();
    if (opened == null) return null;
    final (l, c) = opened;
    try {
      final result = await fn(l, c);
      if (l.revoked) {
        await saveLink((await link() ?? l).copyWith(revoked: false));
      }
      return result;
    } on WatcherFailure catch (f) {
      if (f.kind == WatcherFailureKind.unauthorized) {
        final current = await link();
        if (current != null) await saveLink(current.copyWith(revoked: true));
      }
      rethrow;
    } finally {
      c.close();
    }
  }
}

/// [WatcherRepo] over HTTP with the config sync from docs/05-mobile-app.md.
class RealWatcherRepo implements WatcherRepo {
  RealWatcherRepo(this.session, this.config);

  /// How often a 409 is answered by applying the pending edits again.
  static const maxRebase = 3;

  final WatcherSession session;
  final ConfigStore config;

  /// Edits made since the watcher last accepted the config. Lost when the
  /// app closes; a 409 then asks the user instead.
  final List<ConfigEdit> _pending = [];
  Future<void> _queue = Future.value();

  /// Runs [fn] after every earlier sync step, so two never overlap.
  Future<T> _serial<T>(Future<T> Function() fn) {
    final next = _queue.then((_) => fn());
    _queue = next.then((_) {}, onError: (_) {});
    return next;
  }

  /// Called after each local edit. Marks the config dirty and syncs in the
  /// background.
  Future<void> recordEdit(ConfigEdit edit) async {
    final l = await session.link();
    if (l == null) return;
    _pending.add(edit);
    if (!l.dirty) await session.saveLink(l.copyWith(dirty: true));
    unawaited(sync());
  }

  @override
  Future<WatcherLink?> link() => session.link();

  @override
  Future<PairOutcome> pair({
    required Uri base,
    required String code,
    required String deviceName,
  }) => _serial(() async {
    final c = session.client(base);
    final PairResult paired;
    try {
      paired = await c.pair(code: code, deviceName: deviceName);
    } finally {
      c.close();
    }
    await session.saveToken(paired.token);
    await session.saveLink(
      WatcherLink(
        url: base.toString(),
        deviceId: paired.deviceId,
        deviceName: deviceName,
      ),
    );
    _pending.clear();
    final outcome = await session.use((l, c) async {
      final remote = await c.config();
      final local = await config.load();
      if (remote.revision == 0) {
        final saved = await c.putConfig(local.copyWith(revision: 0));
        await _synced(saved.revision);
        return PairOutcome.sent;
      }
      if (local.servers.isEmpty && local.apps.isEmpty) {
        await config.replace(remote);
        await _synced(remote.revision);
        return PairOutcome.restored;
      }
      await session.saveLink(
        l.copyWith(revision: remote.revision, needsChoice: true),
      );
      return PairOutcome.needsChoice;
    });
    return outcome!;
  });

  Future<void> _synced(int revision) async {
    final l = await session.link();
    if (l == null) return;
    await session.saveLink(
      l.copyWith(
        revision: revision,
        dirty: _pending.isNotEmpty,
        needsChoice: false,
        syncedAt: session.now(),
      ),
    );
  }

  @override
  Future<void> useWatcherConfig() => _serial(() async {
    await session.use((l, c) async {
      final remote = await c.config();
      _pending.clear();
      await config.replace(remote);
      await _synced(remote.revision);
    });
  });

  @override
  Future<void> usePhoneConfig() => _serial(() async {
    await session.use((l, c) async {
      var revision = (await c.config()).revision;
      final local = await config.load();
      for (var i = 0; ; i++) {
        try {
          final saved = await c.putConfig(local.copyWith(revision: revision));
          _pending.clear();
          await _synced(saved.revision);
          return;
        } on ConfigConflict catch (e) {
          if (i >= maxRebase) rethrow;
          revision = e.latest.revision;
        }
      }
    });
  });

  @override
  Future<void> unpair() => _serial(() async {
    try {
      await session.use((l, c) => c.setPushToken(null));
    } on WatcherFailure {
      // The watcher may be gone already; forget it anyway.
    }
    _pending.clear();
    await session.forget();
  });

  @override
  Future<SyncResult> sync() => _serial(() async {
    try {
      final result = await session.use(_sync);
      return result ?? SyncResult.none;
    } on WatcherFailure catch (f) {
      return f.kind == WatcherFailureKind.unauthorized
          ? SyncResult.revoked
          : SyncResult.unreachable;
    } on ContractException {
      return SyncResult.unreachable;
    }
  });

  Future<SyncResult> _sync(WatcherLink l, WatcherClient c) async {
    if (l.needsChoice) return SyncResult.needsChoice;
    if (!l.dirty) {
      final remote = await c.config();
      if (remote.revision != l.revision) {
        await config.replace(remote);
        await _synced(remote.revision);
      } else {
        await session.saveLink(l.copyWith(syncedAt: session.now()));
      }
      return SyncResult.synced;
    }
    var revision = l.revision;
    for (var i = 0; i <= maxRebase; i++) {
      final sent = _pending.length;
      final local = await config.load();
      try {
        final saved = await c.putConfig(local.copyWith(revision: revision));
        _pending.removeRange(0, sent);
        await _synced(saved.revision);
        if (_pending.isEmpty) return SyncResult.synced;
        revision = saved.revision; // edits arrived meanwhile: send them too
      } on ConfigConflict catch (e) {
        if (_pending.isEmpty) {
          // The edits were lost with an app restart: let the user choose.
          await session.saveLink(
            l.copyWith(revision: e.latest.revision, needsChoice: true),
          );
          return SyncResult.needsChoice;
        }
        final rebased = _pending.fold(e.latest, (cfg, edit) => edit(cfg));
        await config.replace(rebased);
        revision = e.latest.revision;
      }
    }
    final now = await session.link();
    if (now != null) await session.saveLink(now.copyWith(needsChoice: true));
    return SyncResult.needsChoice;
  }

  @override
  Future<ServerToken> serverToken(String serverId) async {
    // The watcher knows only servers in the saved config.
    await sync();
    final t = await session.use((l, c) => c.serverToken(serverId));
    if (t == null) throw const WatcherFailure(WatcherFailureKind.notFound);
    return t;
  }

  @override
  Future<void> testNotification() async {
    final ok = await session.use((l, c) async {
      await c.testNotification();
      return true;
    });
    if (ok == null) throw const WatcherFailure(WatcherFailureKind.notFound);
  }

  @override
  Future<void> setPushToken(String? token) async {
    await session.use((l, c) => c.setPushToken(token));
  }
}

/// [AppRepo] on the watcher, keeping the last state for when it cannot be
/// reached.
class WatcherAppRepo implements AppRepo {
  const WatcherAppRepo(this.session);

  final WatcherSession session;

  @override
  Future<WatcherState?> state() async {
    if (await session.link() == null) return null;
    try {
      final text = await session.use((l, c) => c.stateText());
      if (text == null) return null;
      final state = WatcherState.fromJson(jsonDecode(text) as Json);
      await session.cacheState(text);
      return state;
    } on WatcherFailure {
      return _cached();
    } on ContractException {
      return _cached();
    } on FormatException {
      return _cached();
    }
  }

  Future<WatcherState?> _cached() async {
    final text = await session.cachedState();
    if (text == null) return null;
    try {
      return WatcherState.fromJson(jsonDecode(text) as Json, cached: true);
    } catch (_) {
      return null;
    }
  }

  @override
  Future<AppHistory?> history(String appId, UptimeRange range) =>
      session.use((l, c) => c.appHistory(appId, range));
}

/// [AlertRepo] on the watcher.
class WatcherAlertRepo implements AlertRepo {
  const WatcherAlertRepo(this.session);

  final WatcherSession session;

  @override
  Future<AlertPage> list({String? before}) async =>
      await session.use((l, c) => c.alerts(before: before)) ??
      const AlertPage(alerts: [], nextBefore: null);

  @override
  Future<void> mute(String id, Duration duration) async {
    await session.use((l, c) => c.mute(id, duration.inMinutes));
  }
}
