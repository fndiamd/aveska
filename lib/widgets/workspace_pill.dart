import 'package:material_ui/material_ui.dart';

import '../theme/app_theme.dart';
import '../theme/aveska_tokens.dart';

/// Rounded bar at the top of the monitor screen: the current workspace (tap
/// to switch) and a round add button.
class WorkspacePill extends StatelessWidget {
  const WorkspacePill({
    super.key,
    required this.name,
    required this.detail,
    required this.onOpen,
    required this.onAdd,
  });

  final String name;
  final String detail;
  final VoidCallback? onOpen;
  final VoidCallback? onAdd;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return DecoratedBox(
      decoration: ShapeDecoration(
        color: c.sheet,
        shape: StadiumBorder(side: BorderSide(color: c.line)),
        shadows: liftShadow(c),
      ),
      child: Padding(
        padding: const EdgeInsets.all(AppSpace.s1),
        child: Row(
          children: [
            Expanded(
              child: Semantics(
                button: true,
                label: 'Ganti workspace, sekarang $name',
                excludeSemantics: true,
                child: InkWell(
                  onTap: onOpen,
                  customBorder: const StadiumBorder(),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: AppSize.touch),
                    child: Padding(
                      padding: const EdgeInsetsDirectional.only(
                        start: AppSpace.s3,
                        end: AppSpace.s2,
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.folder_outlined),
                          const SizedBox(width: AppSpace.s3),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Text(
                                  name,
                                  style: context.text.titleMedium,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                Text(
                                  detail,
                                  style: context.text.bodyMedium?.copyWith(
                                    color: c.muted,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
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
            IconButton.filled(
              onPressed: onAdd,
              tooltip: 'Tambah VPS atau app',
              style: IconButton.styleFrom(
                backgroundColor: c.action,
                foregroundColor: c.onAction,
                minimumSize: const Size.square(AppSize.touch),
              ),
              icon: const Icon(Icons.add),
            ),
          ],
        ),
      ),
    );
  }
}
