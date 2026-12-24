import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/models/config.dart';
import '../../data/providers.dart';
import '../../widgets/app_sheet.dart';
import '../monitor/monitor_controller.dart';
import 'forms.dart';

Future<void> openAppForm(
  BuildContext context, {
  AppConfig? app,
  String? workspaceId,
  String? serverId,
}) => showSheet<void>(
  context,
  (_) => AppForm(app: app, workspaceId: workspaceId, serverId: serverId),
);

/// Add or edit an app. Picking the collector's app name links errors,
/// queue and scheduler to this URL.
class AppForm extends ConsumerStatefulWidget {
  const AppForm({super.key, this.app, this.workspaceId, this.serverId});

  final AppConfig? app;
  final String? workspaceId;
  final String? serverId;

  @override
  ConsumerState<AppForm> createState() => _AppFormState();
}

class _AppFormState extends ConsumerState<AppForm> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.app?.name);
  late final _url = TextEditingController(text: widget.app?.url ?? 'https://');
  late final _path = TextEditingController(
    text: widget.app?.healthPath ?? '/up',
  );
  String? _workspaceId;
  late String? _serverId = widget.app?.serverId ?? widget.serverId;
  late String? _collectorApp = widget.app?.collectorApp;

  @override
  void dispose() {
    _name.dispose();
    _url.dispose();
    _path.dispose();
    super.dispose();
  }

  Future<void> _save(String workspaceId) async {
    if (!_form.currentState!.validate()) return;
    final id = widget.app?.id ?? ref.read(workspaceRepoProvider).newId('a');
    final path = _path.text.trim();
    final app = AppConfig(
      id: id,
      workspaceId: workspaceId,
      serverId: _serverId,
      collectorApp: _serverId == null ? null : _collectorApp,
      name: _name.text.trim(),
      url: _url.text.trim().replaceFirst(RegExp(r'/+$'), ''),
      healthPath: path.startsWith('/') ? path : '/$path',
    );
    await ref.read(workspaceRepoProvider).saveApp(app);
    ref.invalidate(monitorProvider);
    ref.read(selectedWorkspaceProvider.notifier).select(workspaceId);
    if (!mounted) return;
    final router = GoRouter.of(context);
    final messenger = ScaffoldMessenger.of(context);
    Navigator.of(context).pop();
    if (widget.app == null) router.push('/app/$id');
    messenger.showSnackBar(const SnackBar(content: Text('App disimpan')));
  }

  @override
  Widget build(BuildContext context) {
    final data = ref.watch(monitorProvider).value;
    final config = data?.config;
    final workspaces = config?.workspaces ?? const <Workspace>[];
    final selected = ref.watch(selectedWorkspaceProvider);
    final workspaceId =
        _workspaceId ??
        widget.app?.workspaceId ??
        widget.workspaceId ??
        selected ??
        (workspaces.isEmpty ? '' : workspaces.first.id);
    final servers = [
      for (final s in config?.servers ?? const <ServerConfig>[])
        if (s.workspaceId == workspaceId) s,
    ];
    final serverId = servers.any((s) => s.id == _serverId) ? _serverId : null;
    final known = serverId == null
        ? const <String>[]
        : [
            for (final a in data?.readings[serverId]?.snapshot?.apps ?? [])
              a.name,
          ];

    return AppSheet(
      title: widget.app == null ? 'Tambah app' : 'Ubah app',
      footer: SheetFooter(
        actionLabel: 'Simpan app',
        dark: false,
        onAction: () => _save(workspaceId),
      ),
      child: Form(
        key: _form,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SheetQuestion(
              title: 'App mana yang dicek?',
              text:
                  'Laravel 11 ke atas punya endpoint /up. Untuk app lain, '
                  'pakai /.',
            ),
            LabeledField(
              label: 'Nama',
              hint: 'Portal berita',
              controller: _name,
              validator: (v) => requiredText(v, 'Isi nama app.'),
            ),
            LabeledField(
              label: 'URL',
              hint: 'https://example.com',
              controller: _url,
              keyboardType: TextInputType.url,
              validator: (v) =>
                  validHttpUrl(v, 'URL harus diawali http:// atau https://.'),
            ),
            LabeledField(
              label: 'Endpoint kesehatan',
              controller: _path,
              keyboardType: TextInputType.url,
              validator: (v) => requiredText(v, 'Isi endpoint, misalnya /.'),
            ),
            if (workspaces.isNotEmpty)
              LabeledDropdown<String>(
                label: 'Workspace',
                value: workspaceId,
                items: [for (final w in workspaces) (w.id, w.name)],
                onChanged: (v) => setState(() {
                  _workspaceId = v;
                  _serverId = null;
                }),
              ),
            LabeledDropdown<String?>(
              label: 'Berjalan di VPS (opsional)',
              value: serverId,
              items: [
                (null, 'Tanpa VPS'),
                for (final s in servers) (s.id, s.name),
              ],
              onChanged: (v) => setState(() {
                _serverId = v;
                _collectorApp = null;
              }),
            ),
            if (known.isNotEmpty)
              LabeledDropdown<String?>(
                label: 'Nama app di collector',
                value: known.contains(_collectorApp) ? _collectorApp : null,
                items: [
                  (null, 'Tidak dihubungkan'),
                  for (final n in known) (n, n),
                ],
                onChanged: (v) => setState(() => _collectorApp = v),
              ),
          ],
        ),
      ),
    );
  }
}
