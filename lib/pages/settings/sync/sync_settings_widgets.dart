import 'package:flutter/material.dart';

import 'package:kazumi/bean/widget/loading_indicator.dart';
import 'package:kazumi/bean/widget/state_presentation.dart';
import 'package:kazumi/pages/settings/sync/sync_settings_controller.dart';

/// Fills a narrow list, and stacks once the labels no longer fit side by side.
class SyncActions extends StatelessWidget {
  const SyncActions({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final minWidth = MediaQuery.textScalerOf(context).scale(148);
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth;
          if (width < (minWidth + 8) * children.length - 8) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 8,
              children: children,
            );
          }
          return Row(
            spacing: 8,
            children: [
              for (final child in children)
                width < 480 ? Expanded(child: child) : child,
            ],
          );
        },
      ),
    );
  }
}

class SyncActionButton extends StatelessWidget {
  const SyncActionButton({
    super.key,
    required this.label,
    required this.icon,
    required this.onPressed,
    this.primary = false,
    this.busy = false,
    this.horizontalPadding = 16,
  });

  final String label;
  final IconData icon;
  final VoidCallback? onPressed;
  final bool primary;
  final bool busy;
  final double horizontalPadding;

  @override
  Widget build(BuildContext context) {
    final build = primary ? FilledButton.icon : FilledButton.tonalIcon;
    return SpringButtonShape(
      style: StateActionButton.styleOf(context, medium: true).copyWith(
        visualDensity: VisualDensity.standard,
        iconSize: const WidgetStatePropertyAll(24),
        textStyle:
            WidgetStatePropertyAll(Theme.of(context).textTheme.titleMedium),
        padding: WidgetStatePropertyAll(
            EdgeInsets.symmetric(horizontal: horizontalPadding)),
      ),
      builder: (style, states) => build(
        style: style,
        statesController: states,
        onPressed: onPressed,
        icon: busy ? const LoadingIndicator(size: 24) : Icon(icon),
        label: Text(label),
      ),
    );
  }
}

class SyncButton extends StatelessWidget {
  const SyncButton({
    super.key,
    required this.progress,
    required this.onPressed,
  });

  final SyncProgress? progress;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final progress = this.progress;
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 200);
    return AnimatedSize(
      duration: duration,
      alignment: AlignmentDirectional.topStart,
      child: AnimatedSwitcher(
        duration: duration,
        layoutBuilder: (current, previous) => Stack(
          alignment: AlignmentDirectional.topStart,
          children: [...previous, ?current],
        ),
        child: progress == null
            ? SyncActions(children: [
                SyncActionButton(
                  label: '立即同步',
                  icon: Icons.sync_rounded,
                  onPressed: onPressed,
                  primary: true,
                  horizontalPadding: 24,
                ),
              ])
            : _buildProgress(context, progress),
      ),
    );
  }

  Widget _buildProgress(BuildContext context, SyncProgress progress) {
    final text = Theme.of(context).textTheme;
    final color = Theme.of(context).colorScheme.onSurfaceVariant;
    final title = '正在同步${progress.item.label}';
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [
          Row(
            spacing: 16,
            children: [
              Expanded(
                child: Semantics(
                  liveRegion: true,
                  child: Text(title, style: text.titleMedium),
                ),
              ),
              if (progress.steps > 1)
                Text(
                  '第 ${progress.step} / ${progress.steps} 步',
                  style: text.labelLarge?.copyWith(color: color),
                ),
            ],
          ),
          LinearProgressIndicator(
            value: progress.value,
            semanticsLabel: title,
          ),
          Text(
            progress.detail,
            style: text.bodyMedium?.copyWith(
              color: color,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}
