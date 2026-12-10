// SilverTape — https://github.com/jeronimofs/silvertape-app
// Copyright 2026 Jerônimo Fagundes da Silva
// Licensed under the PolyForm Noncommercial License 1.0.0
// (see LICENSE). Required Notice: Copyright 2026 Jerônimo Fagundes da Silva.

import 'package:material_ui/material_ui.dart';

import '../theme/silvertape_theme.dart';

/// Unified card container with 1px hairline border and 16px radius.
class SilverTapeCard extends StatelessWidget {
  const SilverTapeCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.onTap,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = SilverTapeTheme.colorsOf(context);
    final borderRadius = BorderRadius.circular(SilverTapeTheme.cardRadius);

    final content = Container(
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: borderRadius,
        border: Border.all(color: colors.border),
      ),
      padding: padding,
      child: child,
    );

    if (onTap == null) return content;

    return Semantics(
      button: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: borderRadius,
        child: content,
      ),
    );
  }
}

enum SilverTapePillTone { neutral, accent, danger, success }

/// Compact status pill used across Digest, Following, and Settings.
class SilverTapePill extends StatelessWidget {
  const SilverTapePill({
    super.key,
    required this.label,
    this.tone = SilverTapePillTone.neutral,
    this.icon,
  });

  final String label;
  final SilverTapePillTone tone;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final colors = SilverTapeTheme.colorsOf(context);
    final (Color bg, Color fg) = switch (tone) {
      SilverTapePillTone.neutral => (colors.surfaceAlt, colors.textSecondary),
      SilverTapePillTone.accent => (colors.accentSoft, colors.accent),
      SilverTapePillTone.danger => (colors.dangerSoft, colors.danger),
      SilverTapePillTone.success => (colors.successSoft, colors.success),
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 13, color: fg),
            const SizedBox(width: 4),
          ],
          Text(
            label,
            style: TextStyle(
              color: fg,
              fontSize: 11,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

/// Top header bar with bottom 1px divider.
class SilverTapeHeader extends StatelessWidget {
  const SilverTapeHeader({
    super.key,
    required this.title,
    this.trailing,
  });

  final String title;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final colors = SilverTapeTheme.colorsOf(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: colors.surface,
        border: Border(bottom: BorderSide(color: colors.border)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              style: TextStyle(
                color: colors.textPrimary,
                fontSize: 16,
                fontWeight: FontWeight.w600,
                letterSpacing: -0.2,
              ),
              overflow: TextOverflow.ellipsis,
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }
}

/// Centered empty/actionable state using the unified SilverTape design system.
class SilverTapeEmptyState extends StatelessWidget {
  const SilverTapeEmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
    this.actionLabel,
    this.onAction,
  });

  final IconData icon;
  final String title;
  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final colors = SilverTapeTheme.colorsOf(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 380),
          child: SilverTapeCard(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    color: colors.accentSoft,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Icon(icon, color: colors.accent, size: 24),
                ),
                const SizedBox(height: 14),
                Text(
                  title,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  message,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: colors.textSecondary,
                    fontSize: 13,
                    height: 1.45,
                  ),
                ),
                if (actionLabel != null && onAction != null) ...[
                  const SizedBox(height: 16),
                  FilledButton(
                    onPressed: onAction,
                    child: Text(actionLabel!),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
