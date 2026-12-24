import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../data/models/health.dart';
import '../theme/app_theme.dart';
import '../theme/aveska_tokens.dart';
import 'health_style.dart';

/// Building blocks shared by the server and app detail screens.

/// Hero illustration on top, a rounded body sliding over it, floating back
/// and menu buttons, and a dock at the bottom.
class DetailFrame extends StatelessWidget {
  const DetailFrame({
    super.key,
    required this.health,
    required this.hero,
    required this.children,
    required this.dock,
    required this.onMenu,
    this.onRefresh,
  });

  final Health health;
  final Widget hero;
  final List<Widget> children;
  final Widget dock;
  final VoidCallback? onMenu;
  final Future<void> Function()? onRefresh;

  static const heroHeight = AppSize.touch * 6;
  static const _overlap = AppSpace.s6 - AppSpace.s1;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    // Hero and body share one Column so the body paints over the hero's
    // bottom edge; separate slivers would paint the hero on top.
    final scroll = CustomScrollView(
      physics: const AlwaysScrollableScrollPhysics(),
      slivers: [
        SliverToBoxAdapter(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                constraints: const BoxConstraints(minHeight: heroHeight),
                color: health.art(c),
                alignment: Alignment.center,
                padding: const EdgeInsets.fromLTRB(
                  AppSpace.s5,
                  AppSize.touch + AppSpace.s2,
                  AppSpace.s5,
                  AppSpace.s6 + AppSpace.s2,
                ),
                child: ExcludeSemantics(child: hero),
              ),
              Transform.translate(
                offset: const Offset(0, -_overlap),
                // Material, not a decorated box, so list tiles show their ink.
                child: Material(
                  color: c.bg,
                  shape: const RoundedRectangleBorder(
                    borderRadius: BorderRadius.vertical(
                      top: Radius.circular(AppRadius.xl),
                    ),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(AppSpace.s5),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: children,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );

    return Scaffold(
      body: Stack(
        children: [
          if (onRefresh != null)
            RefreshIndicator(onRefresh: onRefresh!, child: scroll)
          else
            scroll,
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpace.s4,
                vertical: AppSpace.s2,
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  FloatingRoundButton(
                    icon: Icons.arrow_back,
                    tooltip: 'Kembali',
                    onPressed: () => Navigator.of(context).maybePop(),
                  ),
                  if (onMenu != null)
                    FloatingRoundButton(
                      icon: Icons.more_horiz,
                      tooltip: 'Menu',
                      onPressed: onMenu!,
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
      bottomNavigationBar: dock,
    );
  }
}

class FloatingRoundButton extends StatelessWidget {
  const FloatingRoundButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return DecoratedBox(
      decoration: ShapeDecoration(
        color: c.sheet,
        shape: const CircleBorder(),
        shadows: liftShadow(c),
      ),
      child: IconButton(
        onPressed: onPressed,
        tooltip: tooltip,
        icon: Icon(icon, color: c.ink),
        style: IconButton.styleFrom(
          minimumSize: const Size.square(AppSize.touch),
        ),
      ),
    );
  }
}

/// Name and one line under it, centered, at the top of a detail body.
class DetailTitle extends StatelessWidget {
  const DetailTitle({super.key, required this.title, required this.subtitle});

  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Semantics(
          header: true,
          child: Text(
            title,
            textAlign: TextAlign.center,
            style: context.text.titleLarge,
          ),
        ),
        const SizedBox(height: AppSpace.s1),
        Text(
          subtitle,
          textAlign: TextAlign.center,
          style: context.text.bodyMedium?.copyWith(color: context.colors.muted),
        ),
      ],
    );
  }
}

class TrioItem {
  const TrioItem(this.value, this.label, {this.health});

  final String value;
  final String label;

  /// Colours the value and adds the status icon.
  final Health? health;
}

/// Three key numbers side by side, separated by thin lines.
class Trio extends StatelessWidget {
  const Trio({super.key, required this.items});

  final List<TrioItem> items;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    Widget cell(TrioItem t) {
      final h = t.health;
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: AppSpace.s1),
        child: Column(
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (h != null) ...[
                  Icon(
                    h.icon,
                    size: AppSpace.s4 + AppSpace.s1,
                    color: h.color(c),
                  ),
                  const SizedBox(width: AppSpace.s1),
                ],
                Flexible(
                  child: Text(
                    t.value,
                    textAlign: TextAlign.center,
                    style: context.text.titleMedium?.copyWith(
                      color: h?.color(c),
                    ),
                  ),
                ),
              ],
            ),
            Text(
              t.label,
              textAlign: TextAlign.center,
              style: context.text.bodyMedium?.copyWith(color: c.muted),
            ),
          ],
        ),
      );
    }

    // Large text cannot fit three columns without breaking words, so each
    // number gets its own row.
    if (context.largeText) {
      return Column(
        children: [
          for (final (i, t) in items.indexed) ...[
            if (i > 0) Divider(color: c.line),
            MergeSemantics(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: AppSpace.s2),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        t.label,
                        style: context.text.bodyMedium?.copyWith(
                          color: c.muted,
                        ),
                      ),
                    ),
                    const SizedBox(width: AppSpace.s3),
                    if (t.health != null) ...[
                      Icon(
                        t.health!.icon,
                        size: AppSpace.s4 + AppSpace.s1,
                        color: t.health!.color(c),
                      ),
                      const SizedBox(width: AppSpace.s1),
                    ],
                    Text(
                      t.value,
                      style: context.text.titleMedium?.copyWith(
                        color: t.health?.color(c),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      );
    }

    return MergeSemantics(
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (i, t) in items.indexed) ...[
              if (i > 0) VerticalDivider(color: c.line, width: 1),
              Expanded(child: cell(t)),
            ],
          ],
        ),
      ),
    );
  }
}

/// A titled section with a line above it.
class DetailSection extends StatelessWidget {
  const DetailSection({super.key, required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(top: AppSpace.s5),
      padding: const EdgeInsets.only(top: AppSpace.s5),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: context.colors.line)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: Text(title, style: context.text.titleMedium),
          ),
          const SizedBox(height: AppSpace.s2),
          child,
        ],
      ),
    );
  }
}

enum AdviceTone { ok, warn, down, info }

class Advice {
  const Advice(this.tone, this.title, this.detail);

  final AdviceTone tone;
  final String title;
  final String detail;
}

/// Numbers translated into problems and next steps.
class AdviceList extends StatelessWidget {
  const AdviceList({super.key, required this.items});

  final List<Advice> items;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Column(
      children: [
        for (final a in items)
          MergeSemantics(
            child: ListTile(
              leading: Icon(
                switch (a.tone) {
                  AdviceTone.ok => Health.ok.icon,
                  AdviceTone.warn => Health.warn.icon,
                  AdviceTone.down => Health.down.icon,
                  AdviceTone.info => Icons.lock_outline,
                },
                size: AppSpace.s6 - AppSpace.s1,
                color: switch (a.tone) {
                  AdviceTone.ok => c.ok,
                  AdviceTone.warn => c.warn,
                  AdviceTone.down => c.down,
                  AdviceTone.info => c.ink,
                },
              ),
              title: Text(a.title, style: context.text.titleMedium),
              subtitle: Text(a.detail),
            ),
          ),
      ],
    );
  }
}

/// Horizontal row of single-choice chips.
class ChoiceChips<T> extends StatelessWidget {
  const ChoiceChips({
    super.key,
    required this.options,
    required this.selected,
    required this.onSelect,
  });

  final List<(T, String)> options;
  final T selected;
  final ValueChanged<T> onSelect;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          for (final (i, (value, label)) in options.indexed) ...[
            if (i > 0) const SizedBox(width: AppSpace.s2),
            ChoiceChip(
              label: Text(label),
              selected: value == selected,
              onSelected: (_) => onSelect(value),
              labelStyle: context.text.labelMedium?.copyWith(
                color: value == selected ? c.bg : c.ink,
              ),
              side: BorderSide(color: value == selected ? c.ink : c.line),
            ),
          ],
        ],
      ),
    );
  }
}

/// Status of the data at the bottom of a detail screen, with a refresh
/// button.
class Dock extends StatelessWidget {
  const Dock({
    super.key,
    required this.title,
    required this.detail,
    required this.actionLabel,
    required this.onAction,
  });

  final String title;
  final String detail;
  final String actionLabel;
  final VoidCallback onAction;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final texts = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: context.text.titleMedium),
        Text(detail, style: context.text.bodyMedium?.copyWith(color: c.muted)),
      ],
    );
    final button = FilledButton(onPressed: onAction, child: Text(actionLabel));
    // Large text cannot fit text and button side by side, so they stack.
    final content = context.largeText
        ? Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              texts,
              const SizedBox(height: AppSpace.s2),
              button,
            ],
          )
        : Row(
            children: [
              Expanded(child: texts),
              const SizedBox(width: AppSpace.s4),
              button,
            ],
          );
    return Container(
      decoration: BoxDecoration(
        color: c.bg,
        border: Border(top: BorderSide(color: c.line)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpace.s5,
            vertical: AppSpace.s3,
          ),
          child: content,
        ),
      ),
    );
  }
}

/// Monospace text with a copy button, for commands and keys.
class CodeBlock extends StatefulWidget {
  const CodeBlock({super.key, required this.text, this.onShare});

  final String text;
  final VoidCallback? onShare;

  @override
  State<CodeBlock> createState() => _CodeBlockState();
}

class _CodeBlockState extends State<CodeBlock> {
  bool _copied = false;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(AppSpace.s4),
          decoration: BoxDecoration(
            color: c.surface,
            borderRadius: BorderRadius.circular(AppRadius.md),
          ),
          child: SelectableText(
            widget.text,
            style: context.text.bodyMedium?.copyWith(fontFamily: 'monospace'),
          ),
        ),
        const SizedBox(height: AppSpace.s3),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: () async {
                  await Clipboard.setData(ClipboardData(text: widget.text));
                  if (mounted) setState(() => _copied = true);
                },
                icon: Icon(_copied ? Icons.check_rounded : Icons.copy),
                label: Text(_copied ? 'Tersalin' : 'Salin'),
              ),
            ),
            if (widget.onShare != null) ...[
              const SizedBox(width: AppSpace.s3),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: widget.onShare,
                  icon: const Icon(Icons.share_outlined),
                  label: const Text('Bagikan'),
                ),
              ),
            ],
          ],
        ),
      ],
    );
  }
}
