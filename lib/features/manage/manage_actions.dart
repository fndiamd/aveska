import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/models/config.dart';
import '../../data/providers.dart';
import '../../data/repos/repos.dart';
import '../../theme/app_theme.dart';
import '../../theme/aveska_tokens.dart';
import '../../widgets/app_sheet.dart';
import '../monitor/monitor_controller.dart';
import 'app_sheet_form.dart';
import 'forms.dart';
import 'server_sheet.dart';

/// Menus, deletes with undo, and the workspace form.

const _undoDuration = Duration(seconds: 7);

/// "Ubah" and "Hapus dari aplikasi" for a server.
void openServerMenu(BuildContext context, WidgetRef ref, ServerConfig server) {
  _menu(
    context,
    title: server.name,
    onEdit: () => openServerSheet(context, server: server),
    onDelete: () => _deleteWithUndo(context, ref, (repo, config) async {
      final linked = [
        for (final a in config.apps)
          if (a.serverId == server.id) a,
      ];
      final access = await _terminalAccess(ref, [server]);
      await repo.deleteServer(server.id);
      return () async {
        await repo.saveServer(server);
        await access();
        for (final a in linked) {
          await repo.saveApp(a);
        }
      };
    }),
  );
}

/// Remembers how the terminal signs in to [servers], which goes with them,
/// and returns the action that puts it back.
Future<Future<void> Function()> _terminalAccess(
  WidgetRef ref,
  List<ServerConfig> servers,
) async {
  final store = ref.read(terminalStoreProvider);
  final kept = [for (final s in servers) ?await store.access(s.id)];
  return () async {
    // A key deleted in the meantime has to be picked again.
    final keys = {for (final k in await store.keys()) k.id};
    for (final a in kept) {
      await store.saveAccess(keys.contains(a.keyId) ? a : a.withoutKey());
    }
  };
}

void openAppMenu(BuildContext context, WidgetRef ref, AppConfig app) {
  _menu(
    context,
    title: app.name,
    onEdit: () => openAppForm(context, app: app),
    onDelete: () => _deleteWithUndo(context, ref, (repo, _) async {
      await repo.deleteApp(app.id);
      return () => repo.saveApp(app);
    }),
  );
}

void _menu(
  BuildContext context, {
  required String title,
  required VoidCallback onEdit,
  required VoidCallback onDelete,
}) {
  showAppSheet<void>(
    context,
    title: title,
    builder: (sheet) {
      final c = sheet.colors;
      return Column(
        children: [
          ListTile(
            leading: const Icon(Icons.edit_outlined),
            title: const Text('Ubah'),
            subtitle: const Text('Nama, alamat, dan workspace'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () {
              Navigator.of(sheet).pop();
              onEdit();
            },
          ),
          ListTile(
            leading: Icon(Icons.delete_outline, color: c.down),
            title: Text('Hapus dari aplikasi', style: TextStyle(color: c.down)),
            subtitle: const Text('Tidak mengubah apa pun di server'),
            onTap: () {
              Navigator.of(sheet).pop();
              onDelete();
            },
          ),
        ],
      );
    },
  );
}

/// Runs [delete], returns to the monitor screen and offers undo. [delete]
/// returns the action that restores what it removed.
Future<void> _deleteWithUndo(
  BuildContext context,
  WidgetRef ref,
  Future<Future<void> Function()> Function(
    WorkspaceRepo repo,
    MonitorConfig config,
  )
  delete, {
  String message = 'Dihapus dari aplikasi',
}) async {
  // Captured now: the screen or sheet that started this may close before
  // the user taps Urungkan.
  final container = ProviderScope.containerOf(context, listen: false);
  final messenger = ScaffoldMessenger.of(context);
  final router = GoRouter.of(context);
  final repo = container.read(workspaceRepoProvider);
  final config = await repo.load();
  final restore = await delete(repo, config);
  container.invalidate(monitorProvider);
  router.go('/monitor');
  messenger.showSnackBar(
    SnackBar(
      content: Text(message),
      duration: _undoDuration,
      action: SnackBarAction(
        label: 'Urungkan',
        onPressed: () async {
          await restore();
          container.invalidate(monitorProvider);
        },
      ),
    ),
  );
}

/// New workspace when [workspace] is null, else rename or delete it.
Future<void> openWorkspaceForm(
  BuildContext context,
  WidgetRef ref, {
  Workspace? workspace,
  required bool canDelete,
}) => showSheet<void>(
  context,
  (_) => _WorkspaceForm(workspace: workspace, canDelete: canDelete),
);

class _WorkspaceForm extends ConsumerStatefulWidget {
  const _WorkspaceForm({required this.workspace, required this.canDelete});

  final Workspace? workspace;
  final bool canDelete;

  @override
  ConsumerState<_WorkspaceForm> createState() => _WorkspaceFormState();
}

class _WorkspaceFormState extends ConsumerState<_WorkspaceForm> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.workspace?.name);

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    final id =
        widget.workspace?.id ?? ref.read(workspaceRepoProvider).newId('w');
    await ref
        .read(workspaceRepoProvider)
        .saveWorkspace(Workspace(id: id, name: _name.text.trim()));
    ref.invalidate(monitorProvider);
    if (widget.workspace == null) {
      ref.read(selectedWorkspaceProvider.notifier).select(id);
    }
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    Navigator.of(context).pop();
    messenger.showSnackBar(const SnackBar(content: Text('Workspace disimpan')));
  }

  void _delete() {
    final w = widget.workspace!;
    final container = ProviderScope.containerOf(context, listen: false);
    _deleteWithUndo(context, ref, message: 'Workspace dihapus', (
      repo,
      config,
    ) async {
      final servers = [...config.servers.where((s) => s.workspaceId == w.id)];
      final apps = [...config.apps.where((a) => a.workspaceId == w.id)];
      final access = await _terminalAccess(ref, servers);
      await repo.deleteWorkspace(w.id);
      final rest = config.workspaces.where((x) => x.id != w.id);
      if (container.read(selectedWorkspaceProvider) == w.id &&
          rest.isNotEmpty) {
        container
            .read(selectedWorkspaceProvider.notifier)
            .select(rest.first.id);
      }
      return () async {
        await repo.saveWorkspace(w);
        for (final s in servers) {
          await repo.saveServer(s);
        }
        await access();
        for (final a in apps) {
          await repo.saveApp(a);
        }
      };
    });
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final editing = widget.workspace != null;
    return AppSheet(
      title: editing ? 'Ubah workspace' : 'Workspace baru',
      footer: SheetFooter(
        backLabel: editing && widget.canDelete ? 'Hapus' : null,
        onBack: _delete,
        actionLabel: 'Simpan',
        onAction: _save,
      ),
      child: Form(
        key: _form,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SheetQuestion(
              title: 'Beri nama workspace',
              text: 'Pisahkan kerjaan utama, client, dan server pribadi.',
            ),
            LabeledField(
              label: 'Nama',
              hint: 'Client B',
              controller: _name,
              validator: (v) => requiredText(v, 'Isi nama workspace.'),
            ),
            if (editing && widget.canDelete)
              Padding(
                padding: const EdgeInsets.only(top: AppSpace.s2),
                child: Text(
                  'Menghapus workspace juga menghapus VPS dan app di dalamnya '
                  'dari aplikasi. Collector di server tidak berubah.',
                  style: context.text.bodyMedium?.copyWith(
                    color: context.colors.muted,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
