import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/format.dart';
import '../../data/models/config.dart';
import '../../data/models/health.dart';
import '../../data/providers.dart';
import '../../data/repos/repos.dart';
import '../../theme/app_theme.dart';
import '../../theme/aveska_tokens.dart';
import '../../widgets/app_sheet.dart';
import '../../widgets/category_tabs.dart';
import '../../widgets/empty_state.dart';
import '../../widgets/health_style.dart';
import '../../widgets/resource_card.dart';
import '../../widgets/workspace_pill.dart';
import '../alerts/alerts_screen.dart';
import '../manage/app_sheet_form.dart';
import '../manage/forms.dart';
import '../manage/manage_actions.dart';
import '../manage/server_sheet.dart';
import '../settings/device_key.dart';
import 'monitor_controller.dart';
import 'resource_item.dart';

const _tabs = [
  CategoryTab(value: MonitorTab.all, label: 'Semua', icon: Icons.grid_view),
  CategoryTab(
    value: MonitorTab.issues,
    label: 'Dicek',
    icon: Icons.warning_amber_rounded,
  ),
  CategoryTab(
    value: MonitorTab.servers,
    label: 'VPS',
    icon: Icons.dns_outlined,
  ),
  CategoryTab(value: MonitorTab.apps, label: 'App', icon: Icons.language),
];

/// `/monitor`: workspace, category tabs, problems first.
class MonitorScreen extends ConsumerWidget {
  const MonitorScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(monitorProvider);
    final data = async.value;
    final workspace = data == null ? null : _currentWorkspace(ref, data);

    final List<Widget> body = switch (async) {
      AsyncData(:final value) when workspace != null => _content(
        context,
        ref,
        value,
        workspace,
      ),
      AsyncData() => [
        SliverFillRemaining(
          hasScrollBody: false,
          child: EmptyState(
            icon: Icons.folder_outlined,
            title: 'Belum ada workspace',
            message: 'Buat workspace untuk mengelompokkan VPS dan app.',
          ),
        ),
      ],
      AsyncError(:final error) => [
        SliverFillRemaining(
          hasScrollBody: false,
          child: EmptyState(
            icon: error is OfflineFailure
                ? Icons.cloud_off_outlined
                : Icons.error_outline,
            title: error is OfflineFailure
                ? 'Tidak ada koneksi'
                : 'Data belum bisa dimuat',
            message: error is OfflineFailure
                ? 'HP ini sedang offline dan belum ada data tersimpan.'
                : 'Terjadi kesalahan saat membaca data. Coba lagi sebentar.',
            actionLabel: 'Coba lagi',
            onAction: () => ref.invalidate(monitorProvider),
          ),
        ),
      ],
      _ => [_loading()],
    };

    final summary = workspace == null ? null : data!.summary(workspace);
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          onRefresh: () => ref.read(monitorProvider.notifier).refresh(),
          child: CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              SliverFloatingHeader(
                child: _Header(
                  name: workspace?.name ?? 'Workspace',
                  detail: summary == null
                      ? 'Memuat…'
                      : '${summary.servers} VPS, ${summary.apps} app',
                  onOpen: data == null
                      ? null
                      : () => _openWorkspaces(context, ref, data),
                  onAdd: () => _openAdd(context, workspace),
                ),
              ),
              ...body,
            ],
          ),
        ),
      ),
    );
  }

  static Workspace? _currentWorkspace(WidgetRef ref, MonitorData data) {
    final all = data.config.workspaces;
    if (all.isEmpty) return null;
    final id = ref.watch(selectedWorkspaceProvider);
    return all.firstWhere((w) => w.id == id, orElse: () => all.first);
  }

  Widget _loading() => SliverPadding(
    padding: const EdgeInsets.fromLTRB(
      AppSpace.s5,
      AppSpace.s5,
      AppSpace.s5,
      AppSpace.s6,
    ),
    sliver: SliverList.separated(
      itemCount: 3,
      separatorBuilder: (_, _) => const SizedBox(height: AppSpace.s4),
      itemBuilder: (_, _) => const ResourceCardSkeleton(),
    ),
  );

  List<Widget> _content(
    BuildContext context,
    WidgetRef ref,
    MonitorData data,
    Workspace workspace,
  ) {
    final all = data.inWorkspace(workspace.id);
    final tab = ref.watch(monitorTabProvider);
    final sample = ref.watch(sampleDataProvider);
    final noKey = switch (ref.watch(deviceKeyProvider)) {
      AsyncData(value: null) => true,
      _ => false,
    };
    final now = ref.watch(clockProvider).now();
    final problems = all.where((i) => i.health.isProblem).length;

    final shown = all.where(
      (i) => switch (tab) {
        MonitorTab.all => true,
        MonitorTab.issues => i.health.isProblem,
        MonitorTab.servers => i.kind == ResourceKind.server,
        MonitorTab.apps => i.kind == ResourceKind.app,
      },
    );
    final bad = shown.where((i) => i.health.isProblem).toList();
    final good = shown.where((i) => !i.health.isProblem).toList();

    void open(ResourceItem i) => context.push(
      i.kind == ResourceKind.server ? '/server/${i.id}' : '/app/${i.id}',
    );

    Widget cards(List<ResourceItem> items) => SliverPadding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpace.s5),
      sliver: SliverList.separated(
        itemCount: items.length,
        separatorBuilder: (_, _) => const SizedBox(height: AppSpace.s4),
        itemBuilder: (_, i) =>
            ResourceCard(item: items[i], onTap: () => open(items[i])),
      ),
    );

    final updated = formatClock(data.updatedAt);
    return [
      if (data.offline)
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(
            AppSpace.s5,
            AppSpace.s4,
            AppSpace.s5,
            0,
          ),
          sliver: SliverToBoxAdapter(
            child: NoticeBanner(
              icon: Icons.cloud_off_outlined,
              text:
                  'Offline. Menampilkan data pukul $updated '
                  '(${formatAgo(data.updatedAt, now)}).',
            ),
          ),
        ),
      if (all.isEmpty && noKey)
        // First launch: the key comes first, every install command needs it.
        SliverFillRemaining(
          hasScrollBody: false,
          child: EmptyState(
            icon: Icons.key_outlined,
            title: 'Buat SSH key dulu',
            message:
                'Key HP ini dipakai untuk membaca VPS. Private key-nya tidak '
                'pernah keluar dari HP.',
            actionLabel: 'Buat key',
            onAction: () => showSheet<void>(context, (_) => const KeySheet()),
          ),
        )
      else if (all.isEmpty)
        SliverFillRemaining(
          hasScrollBody: false,
          child: EmptyState(
            icon: Icons.dns_outlined,
            title: 'Workspace masih kosong',
            message: 'Tambahkan VPS atau app pertama untuk mulai memantau.',
            actionLabel: 'Tambah sekarang',
            onAction: () => _openAdd(context, workspace),
          ),
        )
      else ...[
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(
            AppSpace.s5,
            AppSpace.s5,
            AppSpace.s5,
            AppSpace.s4,
          ),
          sliver: SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Semantics(
                  header: true,
                  child: Text(
                    problems > 0
                        ? '$problems hal perlu dicek'
                        : 'Semua berjalan normal',
                    style: context.text.titleLarge,
                  ),
                ),
                const SizedBox(height: AppSpace.s1),
                Text(
                  'Diperbarui $updated.${sample ? ' Data contoh.' : ''}',
                  style: context.text.bodyMedium?.copyWith(
                    color: context.colors.muted,
                  ),
                ),
              ],
            ),
          ),
        ),
        if (bad.isNotEmpty) cards(bad),
        if (good.isNotEmpty) ...[
          if (bad.isNotEmpty || (tab != MonitorTab.all && problems > 0))
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(
                AppSpace.s5,
                AppSpace.s6,
                AppSpace.s5,
                AppSpace.s4,
              ),
              sliver: SliverToBoxAdapter(
                child: Semantics(
                  header: true,
                  child: Text(
                    'Berjalan normal',
                    style: context.text.titleMedium,
                  ),
                ),
              ),
            ),
          cards(good),
        ],
        if (shown.isEmpty)
          SliverFillRemaining(
            hasScrollBody: false,
            child: switch (tab) {
              MonitorTab.issues => const EmptyState(
                icon: Icons.check_rounded,
                title: 'Tidak ada masalah',
                message: 'Semua di workspace ini berjalan normal.',
              ),
              _ => EmptyState(
                icon: tab == MonitorTab.servers
                    ? Icons.dns_outlined
                    : Icons.language,
                title: tab == MonitorTab.servers
                    ? 'Belum ada VPS'
                    : 'Belum ada app',
                message: 'Tambahkan untuk mulai memantau.',
                actionLabel: 'Tambah',
                onAction: () => _openAdd(context, workspace),
              ),
            },
          )
        else
          const SliverToBoxAdapter(child: SizedBox(height: AppSpace.s6)),
      ],
    ];
  }

  void _openWorkspaces(BuildContext context, WidgetRef ref, MonitorData data) {
    final current = _currentWorkspace(ref, data);
    final workspaces = data.config.workspaces;
    showAppSheet<void>(
      context,
      title: 'Workspace',
      footer: Builder(
        builder: (sheet) => SheetFooter(
          actionLabel: 'Tambah workspace',
          onAction: () {
            Navigator.of(sheet).pop();
            openWorkspaceForm(context, ref, canDelete: false);
          },
        ),
      ),
      builder: (sheet) => Column(
        children: [
          for (final w in workspaces)
            _WorkspaceRow(
              summary: data.summary(w),
              current: w.id == current?.id,
              onTap: () {
                ref.read(selectedWorkspaceProvider.notifier).select(w.id);
                ref.read(monitorTabProvider.notifier).select(MonitorTab.all);
                Navigator.of(sheet).pop();
              },
              onEdit: () {
                Navigator.of(sheet).pop();
                openWorkspaceForm(
                  context,
                  ref,
                  workspace: w,
                  canDelete: workspaces.length > 1,
                );
              },
            ),
        ],
      ),
    );
  }

  void _openAdd(BuildContext context, Workspace? workspace) {
    showAppSheet<void>(
      context,
      title: 'Tambah',
      builder: (sheet) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SheetQuestion(
            title: 'Apa yang mau dipantau?',
            text: workspace == null
                ? 'Pilih jenisnya.'
                : 'Masuk ke workspace ${workspace.name}.',
          ),
          ChoiceTile(
            title: 'VPS',
            description: 'CPU, RAM, disk, service, dan login SSH',
            icon: Icons.dns_outlined,
            onTap: () {
              Navigator.of(sheet).pop();
              openServerSheet(context, workspaceId: workspace?.id);
            },
          ),
          const SizedBox(height: AppSpace.s3),
          ChoiceTile(
            title: 'App atau website',
            description: 'Uptime, SSL, dan endpoint Laravel',
            icon: Icons.language,
            onTap: () {
              Navigator.of(sheet).pop();
              openAppForm(context, workspaceId: workspace?.id);
            },
          ),
        ],
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({
    required this.name,
    required this.detail,
    required this.onOpen,
    required this.onAdd,
  });

  final String name;
  final String detail;
  final VoidCallback? onOpen;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Material(
      color: c.bg,
      child: Container(
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: c.line)),
        ),
        padding: const EdgeInsets.only(top: AppSpace.s3),
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: AppSpace.s5),
              child: WorkspacePill(
                name: name,
                detail: detail,
                onOpen: onOpen,
                onAdd: onAdd,
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpace.s5,
                AppSpace.s2,
                AppSpace.s5,
                0,
              ),
              child: Consumer(
                builder: (context, ref, _) => CategoryTabs<MonitorTab>(
                  tabs: _tabs,
                  selected: ref.watch(monitorTabProvider),
                  onSelect: ref.read(monitorTabProvider.notifier).select,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _WorkspaceRow extends StatelessWidget {
  const _WorkspaceRow({
    required this.summary,
    required this.current,
    required this.onTap,
    required this.onEdit,
  });

  final WorkspaceSummary summary;
  final bool current;
  final VoidCallback onTap;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final s = summary;
    final health = s.isEmpty ? Health.ok : s.health;
    final detail = s.isEmpty
        ? 'Masih kosong'
        : s.problems > 0
        ? '${s.problems} perlu dicek'
        : 'Semua normal';
    return Row(
      children: [
        Expanded(
          child: MergeSemantics(
            child: Semantics(
              selected: current,
              button: true,
              child: InkWell(
                onTap: onTap,
                borderRadius: BorderRadius.circular(AppRadius.md),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: AppSpace.s3),
                  child: Row(
                    children: [
                      HealthAvatar(
                        health: health,
                        icon: current ? Icons.check_rounded : null,
                      ),
                      const SizedBox(width: AppSpace.s4),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              s.workspace.name,
                              style: context.text.titleMedium,
                            ),
                            Text(
                              detail,
                              style: context.text.bodyMedium?.copyWith(
                                color: s.problems > 0
                                    ? health.color(c)
                                    : c.muted,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
        IconButton(
          onPressed: onEdit,
          tooltip: 'Ubah ${s.workspace.name}',
          icon: const Icon(Icons.more_horiz),
        ),
      ],
    );
  }
}
