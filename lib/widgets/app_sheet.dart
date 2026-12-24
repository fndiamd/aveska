import 'package:material_ui/material_ui.dart';

import '../theme/app_theme.dart';
import '../theme/aveska_tokens.dart';

/// Opens [AppSheet] content as a modal bottom sheet.
Future<T?> showAppSheet<T>(
  BuildContext context, {
  required String title,
  required WidgetBuilder builder,
  Widget? footer,
}) {
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    // Over the bottom navigation, not inside the tab's navigator.
    useRootNavigator: true,
    builder: (context) =>
        AppSheet(title: title, footer: footer, child: builder(context)),
  );
}

/// Opens a sheet whose widget builds its own [AppSheet], for sheets with
/// state such as multi-step forms.
Future<T?> showSheet<T>(BuildContext context, WidgetBuilder builder) =>
    showModalBottomSheet<T>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      // Over the bottom navigation, not inside the tab's navigator.
      useRootNavigator: true,
      builder: builder,
    );

/// Sheet frame from the prototype: close button, centered title, scrolling
/// body and an optional footer.
class AppSheet extends StatelessWidget {
  const AppSheet({
    super.key,
    required this.title,
    required this.child,
    this.footer,
    this.progress,
  });

  final String title;
  final Widget child;
  final Widget? footer;

  /// Step progress, 0–1, drawn as a thin bar above the footer.
  final double? progress;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Padding(
      // Keeps fields above the keyboard.
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpace.s3,
              vertical: AppSpace.s2,
            ),
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: c.line)),
            ),
            child: Row(
              children: [
                IconButton(
                  onPressed: () => Navigator.of(context).pop(),
                  tooltip: 'Tutup',
                  icon: const Icon(Icons.close),
                ),
                Expanded(
                  child: Semantics(
                    header: true,
                    child: Text(
                      title,
                      textAlign: TextAlign.center,
                      style: context.text.titleMedium,
                    ),
                  ),
                ),
                const SizedBox(width: AppSize.touch),
              ],
            ),
          ),
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(AppSpace.s5),
              child: child,
            ),
          ),
          if (progress != null)
            Semantics(
              label: 'Langkah ${(progress! * 100).round()}%',
              child: LinearProgressIndicator(
                value: progress,
                minHeight: AppSpace.s1,
                color: c.ink,
                backgroundColor: c.line,
              ),
            ),
          if (footer != null)
            Container(
              padding: const EdgeInsets.fromLTRB(
                AppSpace.s5,
                AppSpace.s3,
                AppSpace.s5,
                AppSpace.s4,
              ),
              decoration: BoxDecoration(
                border: Border(top: BorderSide(color: c.line)),
              ),
              child: footer,
            ),
        ],
      ),
    );
  }
}

/// Large tappable option with title, description and icon.
class ChoiceTile extends StatelessWidget {
  const ChoiceTile({
    super.key,
    required this.title,
    required this.description,
    required this.icon,
    required this.onTap,
    this.selected,
  });

  final String title;
  final String description;
  final IconData icon;
  final VoidCallback? onTap;

  /// Null when the tile is an action rather than a choice.
  final bool? selected;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final on = selected ?? false;
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: on ? c.surface : c.sheet,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.md),
          side: BorderSide(
            color: on ? c.ink : c.line,
            width: on ? AppSpace.s1 / 2 : 1,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(AppSpace.s4),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, style: context.text.titleMedium),
                      const SizedBox(height: AppSpace.s1 / 2),
                      Text(
                        description,
                        style: context.text.bodyMedium?.copyWith(
                          color: c.muted,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: AppSpace.s4),
                Icon(icon, size: AppSpace.s6),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
