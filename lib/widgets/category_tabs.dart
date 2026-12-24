import 'package:material_ui/material_ui.dart';

import '../theme/app_theme.dart';
import '../theme/aveska_tokens.dart';

class CategoryTab<T> {
  const CategoryTab({
    required this.value,
    required this.label,
    required this.icon,
  });

  final T value;
  final String label;
  final IconData icon;
}

/// Row of icon tabs under the workspace pill. The selected tab is marked by
/// text weight and an underline, not colour alone.
class CategoryTabs<T> extends StatelessWidget {
  const CategoryTabs({
    super.key,
    required this.tabs,
    required this.selected,
    required this.onSelect,
  });

  final List<CategoryTab<T>> tabs;
  final T selected;
  final ValueChanged<T> onSelect;

  @override
  Widget build(BuildContext context) {
    // Large text cannot share the width evenly without breaking words, so
    // the tabs keep their natural width and scroll sideways instead.
    if (context.largeText) {
      return SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            for (final t in tabs)
              _tab(context, t, padding: AppSpace.s3, wrap: false),
          ],
        ),
      );
    }
    return Row(
      children: [
        for (final t in tabs)
          Expanded(child: _tab(context, t, padding: AppSpace.s1, wrap: true)),
      ],
    );
  }

  Widget _tab(
    BuildContext context,
    CategoryTab<T> t, {
    required double padding,
    required bool wrap,
  }) {
    final c = context.colors;
    final on = t.value == selected;
    return Semantics(
      button: true,
      selected: on,
      excludeSemantics: true,
      label: t.label,
      child: InkWell(
        onTap: () => onSelect(t.value),
        child: Container(
          constraints: const BoxConstraints(
            minHeight: AppSize.touch,
            minWidth: AppSize.touch,
          ),
          padding: EdgeInsets.fromLTRB(
            padding,
            AppSpace.s2,
            padding,
            AppSpace.s3,
          ),
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(
                width: AppSpace.s1 / 2,
                color: on ? c.ink : Colors.transparent,
              ),
            ),
          ),
          child: Column(
            children: [
              Icon(t.icon, color: on ? c.ink : c.muted),
              const SizedBox(height: AppSpace.s1),
              Text(
                t.label,
                textAlign: TextAlign.center,
                softWrap: wrap,
                style: on
                    ? context.text.labelMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      )
                    : context.text.labelMedium?.copyWith(color: c.muted),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
