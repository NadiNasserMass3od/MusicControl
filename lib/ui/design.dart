import 'package:flutter/material.dart';

import '../core/i18n.dart';

/// The shared design system: one set of radii, spacing, type and building
/// blocks that every screen uses, so the app reads as one piece.
class D {
  D._();

  /// Side margin of every list, card and sheet.
  static const double page = 20;

  /// Radius of the big sheet a screen's content sits on.
  static const double sheet = 28;

  /// Radius of a grouped card.
  static const double card = 24;

  /// Radius of artwork and the small square tiles.
  static const double art = 18;

  /// Height of one list row.
  static const double row = 80;

  /// Space between a block and the one under it.
  static const double gap = 12;
}

/// Soft shadow behind the sheet and the floating pill.
List<BoxShadow> softShadow(ColorScheme scheme) => [
      BoxShadow(
        color: Colors.black
            .withValues(alpha: scheme.brightness == Brightness.dark ? 0.4 : 0.06),
        blurRadius: 20,
        offset: const Offset(0, 6),
      ),
    ];

/// A rounded group of rows on the app surface, with thin inset dividers
/// between them, the way the settings groups its entries.
class AppCard extends StatelessWidget {
  const AppCard({
    super.key,
    required this.children,
    this.padding = EdgeInsets.zero,
    this.margin = EdgeInsets.zero,
    this.divided = true,
  });

  final List<Widget> children;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry margin;
  final bool divided;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final rows = <Widget>[];
    for (var i = 0; i < children.length; i++) {
      if (divided && i > 0) {
        rows.add(Divider(
          height: 1,
          indent: D.page,
          endIndent: D.page,
          color: scheme.outlineVariant.withValues(alpha: 0.4),
        ));
      }
      rows.add(children[i]);
    }
    return Padding(
      padding: margin,
      child: Material(
        color: scheme.surfaceContainer,
        borderRadius: BorderRadius.circular(D.card),
        clipBehavior: Clip.antiAlias,
        child: Padding(
          padding: padding,
          child: Column(mainAxisSize: MainAxisSize.min, children: rows),
        ),
      ),
    );
  }
}

/// One grey heading above a group of rows.
class GroupLabel extends StatelessWidget {
  const GroupLabel(this.text, {super.key, this.trailing});
  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(D.page + 4, 20, D.page, 8),
      child: Row(
        children: [
          Expanded(
            child: Text(
              tr(text),
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.2,
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
          if (trailing != null) trailing!,
        ],
      ),
    );
  }
}

/// The one empty state: a round icon, a line of text and an optional button.
class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.icon,
    required this.text,
    this.action,
  });

  final IconData icon;
  final String text;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 84,
              height: 84,
              decoration: BoxDecoration(
                color: scheme.surfaceContainerHigh,
                shape: BoxShape.circle,
              ),
              child: Icon(icon, size: 38, color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: 18),
            Text(
              tr(text),
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 15,
                height: 1.5,
                color: scheme.onSurfaceVariant,
              ),
            ),
            if (action != null) ...[
              const SizedBox(height: 18),
              action!,
            ],
          ],
        ),
      ),
    );
  }
}

/// A list row with its divider stopped short of the start, the way the
/// reference player draws it, so the line begins after the artwork.
class RowDivider extends StatelessWidget {
  const RowDivider({
    super.key,
    required this.child,
    this.start = 0,
    this.end = 0,
  });

  final Widget child;
  final double start;
  final double end;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Stack(
      fit: StackFit.passthrough,
      children: [
        child,
        PositionedDirectional(
          start: start,
          end: end,
          bottom: 0,
          child: Container(
            height: 1,
            color: scheme.outlineVariant.withValues(alpha: 0.35),
          ),
        ),
      ],
    );
  }
}

/// Round icon button with a filled surface, for a screen's main actions.
class RoundAction extends StatelessWidget {
  const RoundAction({
    super.key,
    required this.icon,
    required this.tooltip,
    this.onPressed,
    this.filled = false,
    this.size = 44,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;
  final bool filled;
  final double size;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Tooltip(
      message: tr(tooltip),
      child: Material(
        color: filled ? scheme.primary : scheme.surfaceContainerHigh,
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onPressed,
          child: SizedBox(
            width: size,
            height: size,
            child: Icon(
              icon,
              size: size * 0.52,
              color: filled ? scheme.onPrimary : scheme.onSurface,
            ),
          ),
        ),
      ),
    );
  }
}
