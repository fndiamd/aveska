import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/format.dart';
import '../../data/models/config.dart';
import '../../data/models/health.dart';
import '../../data/models/watcher_misc.dart';
import '../../data/providers.dart';
import '../../data/repos/repos.dart';
import '../../data/watcher/watcher_client.dart';
import '../../theme/app_theme.dart';
import '../../theme/aveska_tokens.dart';
import '../../widgets/app_sheet.dart';
import '../../widgets/detail_parts.dart';
import '../../widgets/empty_state.dart';
import '../../widgets/health_style.dart';
import '../manage/forms.dart';
import '../monitor/monitor_controller.dart';

const muteDuration = Duration(minutes: 30);

class AlertsData {
  const AlertsData({
    required this.alerts,
    required this.updatedAt,
    this.nextBefore,
    this.offline = false,
    this.noWatcher = false,
  });

  final List<Alert> alerts;
  final DateTime updatedAt;

  /// Id to ask the next page with, null on the last page.
  final String? nextBefore;

  /// The watcher could not be reached; [alerts] are from [updatedAt].
  final bool offline;

  /// No watcher is paired, so there are no alerts to show.
  final bool noWatcher;

  AlertsData copyWith({
    List<Alert>? alerts,
    String? Function()? nextBefore,
    bool? offline,
  }) => AlertsData(
    alerts: alerts ?? this.alerts,
    updatedAt: updatedAt,
    nextBefore: nextBefore == null ? this.nextBefore : nextBefore(),
    offline: offline ?? this.offline,
    noWatcher: noWatcher,
  );
}

bool _unreachable(Object e) =>
    e is OfflineFailure ||
    (e is WatcherFailure && e.kind == WatcherFailureKind.unreachable);

class AlertsController extends AsyncNotifier<AlertsData> {
  @override
  Future<AlertsData> build() => _load();

  Future<AlertsData> _load() async {
    final now = ref.read(clockProvider).now();
    if (await ref.read(watcherRepoProvider).link() == null) {
      return AlertsData(alerts: const [], updatedAt: now, noWatcher: true);
    }
    final page = await ref.read(alertRepoProvider).list();
    return AlertsData(
      alerts: page.alerts,
      nextBefore: page.nextBefore,
      updatedAt: now,
    );
  }

  Future<void> refresh() async {
    final previous = state.value;
    try {
      state = AsyncData(await _load());
    } catch (e, st) {
      state = previous != null && _unreachable(e)
          ? AsyncData(previous.copyWith(offline: true))
          : AsyncError(e, st);
    }
  }

  /// Appends the next page.
  Future<void> loadMore() async {
    final current = state.value;
    final before = current?.nextBefore;
    if (current == null || before == null) return;
    final page = await ref.read(alertRepoProvider).list(before: before);
    state = AsyncData(
      current.copyWith(
        alerts: [...current.alerts, ...page.alerts],
        nextBefore: () => page.nextBefore,
      ),
    );
  }

  /// Mutes for [muteDuration], or unmutes when already muted. Returns what
  /// to tell the user.
  Future<String> toggleMute(Alert alert) async {
    final now = ref.read(clockProvider).now();
    final muted = alert.mutedUntil?.isAfter(now) ?? false;
    try {
      await ref
          .read(alertRepoProvider)
          .mute(alert.id, muted ? Duration.zero : muteDuration);
    } on WatcherFailure catch (f) {
      await refresh();
      return f.kind == WatcherFailureKind.conflict
          ? 'Alert ini sudah pulih.'
          : f.text;
    }
    await refresh();
    return muted ? 'Alert dibunyikan lagi' : 'Dibisukan 30 menit';
  }
}

final alertsProvider = AsyncNotifierProvider<AlertsController, AlertsData>(
  AlertsController.new,
  retry: (_, _) => null,
);

class AlertFilter extends Notifier<String?> {
  @override
  String? build() => null;

  void select(String? workspaceId) => state = workspaceId;
}

/// Workspace id to show, null for all.
final alertFilterProvider = NotifierProvider<AlertFilter, String?>(
  AlertFilter.new,
);

Health alertHealth(Alert a) => a.status == AlertStatus.resolved
    ? Health.ok
    : a.severity == AlertSeverity.critical
    ? Health.down
    : Health.warn;

String? alertWorkspace(Alert a, MonitorConfig config) =>
    a.target.type == 'server'
    ? config.server(a.target.id)?.workspaceId
    : config.app(a.target.id)?.workspaceId;

/// `/alerts`.
class AlertsScreen extends ConsumerWidget {
  const AlertsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(alertsProvider);
    final config = ref.watch(monitorProvider).value?.config;
    final filter = ref.watch(alertFilterProvider);
    final now = ref.watch(clockProvider).now();

    final header = [
      SliverPadding(
        padding: const EdgeInsets.fromLTRB(
          AppSpace.s5,
          AppSpace.s6,
          AppSpace.s5,
          AppSpace.s3,
        ),
        sliver: SliverToBoxAdapter(
          child: Semantics(
            header: true,
            child: Text('Alert', style: context.text.titleLarge),
          ),
        ),
      ),
      if (config != null && config.workspaces.length > 1)
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(
            AppSpace.s5,
            0,
            AppSpace.s5,
            AppSpace.s3,
          ),
          sliver: SliverToBoxAdapter(
            child: ChoiceChips<String?>(
              options: [
                (null, 'Semua'),
                for (final w in config.workspaces) (w.id, w.name),
              ],
              selected: filter,
              onSelect: ref.read(alertFilterProvider.notifier).select,
            ),
          ),
        ),
    ];

    final List<Widget> body = switch (async) {
      AsyncData(:final value) => _list(
        context,
        ref,
        value,
        config,
        filter,
        now,
      ),
      AsyncError(:final error) => [
        SliverFillRemaining(
          hasScrollBody: false,
          child: EmptyState(
            icon: _unreachable(error)
                ? Icons.cloud_off_outlined
                : Icons.error_outline,
            title: switch (error) {
              OfflineFailure() => 'Tidak ada koneksi',
              _ when _unreachable(error) => 'Watcher tidak terjangkau',
              _ => 'Alert belum bisa dimuat',
            },
            message: switch (error) {
              OfflineFailure() =>
                'HP ini sedang offline dan belum ada alert tersimpan.',
              WatcherFailure() => error.text,
              _ => 'Terjadi kesalahan saat membaca alert. Coba lagi sebentar.',
            },
            actionLabel: 'Coba lagi',
            onAction: () => ref.invalidate(alertsProvider),
          ),
        ),
      ],
      _ => [
        const SliverFillRemaining(
          hasScrollBody: false,
          child: Center(child: CircularProgressIndicator()),
        ),
      ],
    };

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          onRefresh: () => ref.read(alertsProvider.notifier).refresh(),
          child: CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [...header, ...body],
          ),
        ),
      ),
    );
  }

  List<Widget> _list(
    BuildContext context,
    WidgetRef ref,
    AlertsData data,
    MonitorConfig? config,
    String? filter,
    DateTime now,
  ) {
    final shown = [
      for (final a in data.alerts)
        if (filter == null ||
            (config != null && alertWorkspace(a, config) == filter))
          a,
    ];
    if (data.noWatcher) {
      return [
        SliverFillRemaining(
          hasScrollBody: false,
          child: EmptyState(
            icon: Icons.visibility_outlined,
            title: 'Belum ada watcher',
            message:
                'Alert dinilai oleh watcher di VPS lain, jadi tetap masuk saat '
                'server mati atau aplikasi ditutup.',
            actionLabel: 'Pasang watcher',
            onAction: () => context.go('/settings'),
          ),
        ),
      ];
    }
    return [
      if (data.offline)
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(
            AppSpace.s5,
            0,
            AppSpace.s5,
            AppSpace.s3,
          ),
          sliver: SliverToBoxAdapter(
            child: NoticeBanner(
              icon: Icons.cloud_off_outlined,
              text:
                  'Watcher tidak terjangkau. Menampilkan alert pukul '
                  '${formatClock(data.updatedAt)}.',
            ),
          ),
        ),
      if (shown.isEmpty)
        const SliverFillRemaining(
          hasScrollBody: false,
          child: EmptyState(
            icon: Icons.notifications_none,
            title: 'Tidak ada alert',
            message: 'Semua yang dipantau berjalan normal.',
          ),
        )
      else
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(
            AppSpace.s5,
            0,
            AppSpace.s5,
            AppSpace.s6,
          ),
          sliver: SliverList.list(
            children: [
              for (final a in shown)
                _AlertRow(
                  alert: a,
                  workspace: _workspaceName(a, config),
                  now: now,
                  onTap: () => openAlert(context, ref, a, now),
                ),
              if (data.nextBefore != null)
                Padding(
                  padding: const EdgeInsets.only(top: AppSpace.s3),
                  child: OutlinedButton(
                    onPressed: () => _more(context, ref),
                    child: const Text('Muat alert lama'),
                  ),
                ),
            ],
          ),
        ),
    ];
  }
}

Future<void> _more(BuildContext context, WidgetRef ref) async {
  final messenger = ScaffoldMessenger.of(context);
  try {
    await ref.read(alertsProvider.notifier).loadMore();
  } on WatcherFailure catch (f) {
    messenger.showSnackBar(SnackBar(content: Text(f.text)));
  }
}

String? _workspaceName(Alert a, MonitorConfig? config) {
  final id = config == null ? null : alertWorkspace(a, config);
  return id == null ? null : config!.workspace(id)?.name;
}

String _alertMeta(Alert a, String? workspace, DateTime now) => [
  ?workspace,
  formatAgo(a.startedAt, now),
  if (a.status == AlertStatus.resolved) 'selesai',
  if (a.mutedUntil?.isAfter(now) ?? false) 'dibisukan',
].join(', ');

class _AlertRow extends StatelessWidget {
  const _AlertRow({
    required this.alert,
    required this.workspace,
    required this.now,
    required this.onTap,
  });

  final Alert alert;
  final String? workspace;
  final DateTime now;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final h = alertHealth(alert);
    return MergeSemantics(
      child: ListTile(
        onTap: onTap,
        leading: HealthAvatar(health: h),
        title: Text(alert.title, style: context.text.titleMedium),
        subtitle: Text(_alertMeta(alert, workspace, now)),
      ),
    );
  }
}

/// Round status badge: icon on the soft status colour.
class HealthAvatar extends StatelessWidget {
  const HealthAvatar({super.key, required this.health, this.icon});

  final Health health;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      width: AppSize.touch,
      height: AppSize.touch,
      decoration: BoxDecoration(color: health.art(c), shape: BoxShape.circle),
      child: Icon(
        icon ?? health.icon,
        color: health.color(c),
        semanticLabel: health.label,
      ),
    );
  }
}

void openAlert(BuildContext context, WidgetRef ref, Alert alert, DateTime now) {
  final muted = alert.mutedUntil?.isAfter(now) ?? false;
  final resolved = alert.status == AlertStatus.resolved;
  final route = alert.target.type == 'server'
      ? '/server/${alert.target.id}'
      : '/app/${alert.target.id}';
  showSheet<void>(
    context,
    (sheet) => AppSheet(
      title: 'Detail alert',
      footer: SheetFooter(
        backLabel: resolved
            ? null
            : muted
            ? 'Bunyikan lagi'
            : 'Bisukan 30 menit',
        onBack: () async {
          final messenger = ScaffoldMessenger.of(context);
          Navigator.of(sheet).pop();
          final text = await ref
              .read(alertsProvider.notifier)
              .toggleMute(alert);
          messenger.showSnackBar(SnackBar(content: Text(text)));
        },
        actionLabel: 'Buka detail',
        dark: false,
        onAction: () {
          Navigator.of(sheet).pop();
          context.push(route);
        },
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          HealthAvatar(health: alertHealth(alert)),
          const SizedBox(height: AppSpace.s4),
          Text(alert.title, style: sheet.text.titleLarge),
          const SizedBox(height: AppSpace.s1),
          Text(
            formatWhen(alert.startedAt, now),
            style: sheet.text.bodyMedium?.copyWith(color: sheet.colors.muted),
          ),
          const SizedBox(height: AppSpace.s4),
          Text(alert.body, style: sheet.text.bodyLarge),
          if (resolved && alert.resolvedAt != null) ...[
            const SizedBox(height: AppSpace.s3),
            Text(
              'Pulih pukul ${formatClock(alert.resolvedAt!)}.',
              style: sheet.text.bodyMedium?.copyWith(color: sheet.colors.muted),
            ),
          ],
          if (muted) ...[
            const SizedBox(height: AppSpace.s3),
            Text(
              'Dibisukan sampai ${formatClock(alert.mutedUntil!)}.',
              style: sheet.text.bodyMedium?.copyWith(color: sheet.colors.muted),
            ),
          ],
        ],
      ),
    ),
  );
}
