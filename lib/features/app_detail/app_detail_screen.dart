import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/format.dart';
import '../../data/models/config.dart';
import '../../data/models/health.dart';
import '../../data/models/watcher_misc.dart';
import '../../data/providers.dart';
import '../../theme/app_theme.dart';
import '../../theme/aveska_tokens.dart';
import '../../widgets/detail_parts.dart';
import '../../widgets/heroes.dart';
import '../../widgets/resource_card.dart';
import '../../widgets/status_label.dart';
import '../manage/manage_actions.dart';
import '../monitor/monitor_controller.dart';
import '../server_detail/server_detail_screen.dart';
import 'app_view.dart';

final errorsProvider = FutureProvider.autoDispose
    .family<ErrorReport, (ServerConfig, String)>(
      (ref, arg) => ref.read(serverRepoProvider).errors(arg.$1, arg.$2),
      retry: (_, _) => null,
    );

/// `/app/:id`.
class AppDetailScreen extends ConsumerWidget {
  const AppDetailScreen({super.key, required this.id});

  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(monitorProvider);
    final data = async.value;
    if (data == null) {
      return async.hasError
          ? DetailState.error(async.error!)
          : const DetailState.loading();
    }
    final now = ref.watch(clockProvider).now();
    final v = AppView.from(data, id, now);
    if (v == null) return const DetailState.missing();

    final w = v.watch;
    final health = v.item.health;
    final statusWord = switch (health) {
      Health.ok => 'Online',
      Health.warn => 'Dicek',
      Health.down => 'Mati',
    };

    return DetailFrame(
      health: health,
      hero: BrowserHero(
        value: v.down
            ? 'Timeout'
            : w?.latencyMs == null
            ? '–'
            : '${w!.latencyMs} ms',
        caption: v.down ? 'tidak menjawab' : 'waktu respons',
        down: v.down,
      ),
      onMenu: () => openAppMenu(context, ref, v.app),
      onRefresh: () => ref.read(monitorProvider.notifier).refresh(),
      dock: detailDock(ref, data, unreachable: v.down),
      children: [
        DetailTitle(title: v.app.name, subtitle: v.address),
        const SizedBox(height: AppSpace.s5),
        Trio(
          items: [
            TrioItem(statusWord, 'status', health: health),
            TrioItem(formatPercentFine(w?.uptime24h), 'uptime 24 jam'),
            TrioItem(
              v.sslDays == null
                  ? '–'
                  : v.sslDays! <= 0
                  ? 'Habis'
                  : '${v.sslDays} hari',
              'sisa SSL',
            ),
          ],
        ),
        DetailSection(
          title: 'Ringkasan',
          child: AdviceList(items: v.advice),
        ),
        DetailSection(
          title: 'Pengecekan',
          child: Column(
            children: [
              for (final ch in v.checks)
                MergeSemantics(
                  child: ListTile(
                    title: Text(ch.name),
                    subtitle: ch.detail == null ? null : Text(ch.detail!),
                    trailing: StatusLabel(ch.health, label: ch.state),
                  ),
                ),
              if (w?.checkedAt != null)
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: Text(
                    'Dicek watcher ${formatWhen(w!.checkedAt!, now)}',
                    style: context.text.bodyMedium?.copyWith(
                      color: context.colors.muted,
                    ),
                  ),
                ),
            ],
          ),
        ),
        DetailSection(title: 'Error 24 jam', child: _errors(context, ref, v)),
        DetailSection(
          title: 'Berjalan di',
          child: v.serverItem == null
              ? const ListTile(
                  leading: Icon(Icons.language),
                  title: Text('Tanpa VPS'),
                  subtitle: Text('Hanya dicek dari luar'),
                )
              : ResourceCard(
                  item: v.serverItem!,
                  onTap: () => context.push('/server/${v.server!.id}'),
                ),
        ),
      ],
    );
  }

  Widget _errors(BuildContext context, WidgetRef ref, AppView v) {
    final muted = context.text.bodyMedium?.copyWith(
      color: context.colors.muted,
    );
    final server = v.server;
    final name = v.app.collectorApp;
    if (server == null || name == null) {
      return Text(
        'Hubungkan app ini ke collector di VPS-nya untuk melihat error.',
        style: muted,
      );
    }
    if (!v.serverReachable) {
      return Text('Error tampil saat server terjangkau.', style: muted);
    }
    return switch (ref.watch(errorsProvider((server, name)))) {
      AsyncData(:final value) when value.groups.isEmpty => const ListTile(
        leading: Icon(Icons.check_rounded),
        title: Text('Tidak ada error'),
      ),
      AsyncData(:final value) => Column(
        children: [
          for (final g in value.groups)
            MergeSemantics(
              child: ListTile(
                title: Text(g.type),
                subtitle: Text(
                  [
                    g.location,
                    'terakhir ${formatClock(g.lastAt)}',
                  ].whereType<String>().join(', '),
                ),
                trailing: Text('${g.count}×'),
              ),
            ),
        ],
      ),
      AsyncError() => Text('Error belum bisa dimuat.', style: muted),
      _ => const Padding(
        padding: EdgeInsets.all(AppSpace.s4),
        child: Center(child: CircularProgressIndicator()),
      ),
    };
  }
}
