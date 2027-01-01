import 'package:material_ui/material_ui.dart';

import '../features/monitor/resource_item.dart';
import '../theme/app_theme.dart';
import '../theme/aveska_tokens.dart';
import 'health_style.dart';
import 'status_label.dart';

/// Full-width card for a VPS or an app: name, reason, status, and three
/// metrics. With large system text the metrics stack vertically.
class ResourceCard extends StatelessWidget {
  const ResourceCard({super.key, required this.item, this.onTap});

  final ResourceItem item;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final large = context.largeText;
    final subtitleColor = item.health.isProblem
        ? item.health.color(c)
        : c.muted;

    final titles = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          item.name,
          style: context.text.titleMedium,
          maxLines: large ? 2 : 1,
          overflow: TextOverflow.ellipsis,
        ),
        Text(
          item.subtitle,
          style: context.text.bodyMedium?.copyWith(color: subtitleColor),
          maxLines: large ? 2 : 1,
          overflow: TextOverflow.ellipsis,
        ),
      ],
    );

    final header = Row(
      children: [
        _Avatar(kind: item.kind),
        const SizedBox(width: AppSpace.s3),
        Expanded(child: titles),
        if (!large) ...[
          const SizedBox(width: AppSpace.s3),
          StatusLabel(item.health),
        ],
      ],
    );

    final metrics = large
        ? Column(
            children: [
              for (final (i, m) in item.metrics.indexed) ...[
                if (i > 0) const SizedBox(height: AppSpace.s3),
                MetricColumn(metric: m, inline: true),
              ],
            ],
          )
        : Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final (i, m) in item.metrics.indexed) ...[
                if (i > 0) const SizedBox(width: AppSpace.s4),
                Expanded(child: MetricColumn(metric: m)),
              ],
            ],
          );

    return MergeSemantics(
      child: Semantics(
        button: true,
        child: Material(
          color: c.sheet,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadius.lg),
            side: BorderSide(color: c.line),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.all(AppSpace.s4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  header,
                  if (large) ...[
                    const SizedBox(height: AppSpace.s2),
                    StatusLabel(item.health),
                  ],
                  if (item.notes.isNotEmpty) ...[
                    const SizedBox(height: AppSpace.s3),
                    Wrap(
                      spacing: AppSpace.s4,
                      runSpacing: AppSpace.s1,
                      children: [for (final n in item.notes) _Note(n)],
                    ),
                  ],
                  const SizedBox(height: AppSpace.s4),
                  metrics,
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Neutral colour, so it does not read as the card's status.
class _Note extends StatelessWidget {
  const _Note(this.note);

  final SystemNote note;

  @override
  Widget build(BuildContext context) {
    final color = context.colors.muted;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          switch (note) {
            SystemNote.security => Icons.security_update_warning_outlined,
            SystemNote.reboot => Icons.restart_alt,
          },
          size: AppSpace.s4 + AppSpace.s1,
          color: color,
        ),
        const SizedBox(width: AppSpace.s1),
        Flexible(
          child: Text(
            note.label,
            style: context.text.labelSmall?.copyWith(color: color),
          ),
        ),
      ],
    );
  }
}

class _Avatar extends StatelessWidget {
  const _Avatar({required this.kind});

  final ResourceKind kind;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      width: AppSize.touch,
      height: AppSize.touch,
      decoration: BoxDecoration(color: c.surface, shape: BoxShape.circle),
      child: Icon(
        kind == ResourceKind.server ? Icons.dns_outlined : Icons.language,
        color: c.ink,
        semanticLabel: kind == ResourceKind.server ? 'VPS' : 'App',
      ),
    );
  }
}

/// Label, value and a thin bar. [inline] puts label and value on one line,
/// for large text.
class MetricColumn extends StatelessWidget {
  const MetricColumn({super.key, required this.metric, this.inline = false});

  final MetricValue metric;
  final bool inline;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final label = Text(
      metric.label,
      style: context.text.bodyMedium?.copyWith(color: c.muted),
    );
    final value = Text(metric.text, style: context.text.titleMedium);
    final bar = ClipRRect(
      borderRadius: BorderRadius.circular(AppSpace.s1 / 2),
      child: SizedBox(
        height: AppSpace.s1,
        child: Stack(
          fit: StackFit.expand,
          children: [
            ColoredBox(color: c.surface),
            FractionallySizedBox(
              alignment: AlignmentDirectional.centerStart,
              widthFactor: metric.fraction,
              child: ColoredBox(color: metric.health.color(c)),
            ),
          ],
        ),
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (inline)
          Row(
            children: [
              Expanded(child: label),
              const SizedBox(width: AppSpace.s3),
              value,
            ],
          )
        else ...[
          label,
          value,
        ],
        const SizedBox(height: AppSpace.s2),
        ExcludeSemantics(child: bar),
      ],
    );
  }
}

/// Grey stand-in while data loads, the same size as a [ResourceCard].
class ResourceCardSkeleton extends StatelessWidget {
  const ResourceCardSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    Widget block(double w, double h) => Container(
      width: w,
      height: h,
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(AppRadius.sm),
      ),
    );

    return Container(
      padding: const EdgeInsets.all(AppSpace.s4),
      decoration: BoxDecoration(
        color: c.sheet,
        borderRadius: BorderRadius.circular(AppRadius.lg),
        border: Border.all(color: c.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: AppSize.touch,
                height: AppSize.touch,
                decoration: BoxDecoration(
                  color: c.surface,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: AppSpace.s3),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  block(AppSpace.s6 * 4, AppSpace.s4),
                  const SizedBox(height: AppSpace.s2),
                  block(AppSpace.s6 * 3, AppSpace.s3),
                ],
              ),
            ],
          ),
          const SizedBox(height: AppSpace.s4),
          block(double.infinity, AppSpace.s6 + AppSpace.s3),
        ],
      ),
    );
  }
}
