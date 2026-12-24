import 'package:material_ui/material_ui.dart';

import '../data/models/health.dart';
import '../features/monitor/resource_item.dart';
import '../theme/app_theme.dart';
import '../theme/aveska_tokens.dart';

/// Illustrations that are also data. Only used on detail screens.

const _boxWidth = AppSpace.s6 * 8;
const _slotHeight = AppSpace.s6 + AppSpace.s2;

BoxDecoration _box(AppColors c) => BoxDecoration(
  color: c.sheet,
  borderRadius: BorderRadius.circular(AppRadius.md),
  boxShadow: liftShadow(c),
);

/// A server rack: one slot per metric, filled to its value.
class RackHero extends StatelessWidget {
  const RackHero({super.key, required this.metrics});

  final List<MetricValue> metrics;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      constraints: const BoxConstraints(maxWidth: _boxWidth),
      padding: const EdgeInsets.all(AppSpace.s2),
      decoration: _box(c),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final (i, m) in metrics.indexed) ...[
            if (i > 0) const SizedBox(height: AppSpace.s1),
            ClipRRect(
              borderRadius: BorderRadius.circular(AppRadius.sm),
              child: Stack(
                children: [
                  Positioned.fill(child: ColoredBox(color: c.surface)),
                  Positioned.fill(
                    child: FractionallySizedBox(
                      alignment: AlignmentDirectional.centerStart,
                      widthFactor: m.fraction,
                      child: ColoredBox(
                        color: switch (m.health) {
                          Health.ok => c.okFill,
                          Health.warn => c.warnFill,
                          Health.down => c.downFill,
                        },
                      ),
                    ),
                  ),
                  // Sized by its text, so large text makes taller slots.
                  ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: _slotHeight),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpace.s3,
                        vertical: AppSpace.s1,
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              m.label,
                              style: context.text.labelMedium,
                            ),
                          ),
                          Text(m.text, style: context.text.labelSmall),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// A browser window showing response time and recent checks.
class BrowserHero extends StatelessWidget {
  const BrowserHero({
    super.key,
    required this.value,
    required this.caption,
    required this.down,
  });

  final String value;
  final String caption;
  final bool down;

  static const _bars = 14;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    Widget dot() => Container(
      width: AppSpace.s2,
      height: AppSpace.s2,
      margin: const EdgeInsetsDirectional.only(end: AppSpace.s1),
      decoration: BoxDecoration(color: c.line, shape: BoxShape.circle),
    );
    return Container(
      constraints: const BoxConstraints(maxWidth: _boxWidth),
      padding: const EdgeInsets.all(AppSpace.s2),
      decoration: _box(c),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              dot(),
              dot(),
              dot(),
              Expanded(
                child: Container(
                  height: AppSpace.s3,
                  decoration: BoxDecoration(
                    color: c.surface,
                    borderRadius: BorderRadius.circular(AppRadius.sm),
                  ),
                ),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.all(AppSpace.s2),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(value, style: context.text.headlineMedium),
                Text(
                  caption,
                  style: context.text.bodyMedium?.copyWith(color: c.muted),
                ),
                const SizedBox(height: AppSpace.s2),
                SizedBox(
                  height: AppSpace.s5,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (var i = 0; i < _bars; i++) ...[
                        if (i > 0) const SizedBox(width: AppSpace.s1 / 2),
                        Expanded(
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: down && i >= _bars - 2 ? c.down : c.ok,
                              borderRadius: BorderRadius.circular(
                                AppSpace.s1 / 2,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
