import 'package:flutter/material.dart';
import 'package:kazumi/bean/widget/connected_button_group.dart';
import 'package:kazumi/bean/widget/content_section.dart';
import 'package:kazumi/bean/widget/state_presentation.dart';
import 'package:kazumi/pages/player/controller/player_super_resolution.dart';
import 'package:kazumi/utils/constants.dart';

typedef SuperResolutionSelection = (SuperResolutionMode, SuperResolutionShader);

class SuperResolutionDialog extends StatefulWidget {
  const SuperResolutionDialog({
    super.key,
    required this.mode,
    required this.shader,
  });

  final SuperResolutionMode mode;
  final SuperResolutionShader shader;

  @override
  State<SuperResolutionDialog> createState() => _SuperResolutionDialogState();
}

class _SuperResolutionDialogState extends State<SuperResolutionDialog> {
  late SuperResolutionMode _mode = widget.mode;
  late SuperResolutionShader _shader = widget.shader;

  bool get _showWarning =>
      _mode == SuperResolutionMode.quality &&
      widget.mode != SuperResolutionMode.quality;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final buttonStyle = StateActionButton.styleOf(context);
    final compact =
        MediaQuery.sizeOf(context).height < LayoutBreakpoint.compact['height']!;

    return AlertDialog(
      constraints: const BoxConstraints(minWidth: 280, maxWidth: 440),
      insetPadding: const EdgeInsets.all(24),
      backgroundColor: colors.surfaceContainerHigh,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
      clipBehavior: Clip.antiAlias,
      scrollable: true,
      iconPadding: const EdgeInsets.fromLTRB(24, 24, 24, 0),
      icon: compact
          ? null
          : Center(
              child: Container(
                width: 56,
                height: 56,
                decoration: BoxDecoration(
                  color: colors.primaryContainer,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Icon(
                  Icons.auto_awesome_rounded,
                  color: colors.onPrimaryContainer,
                  size: 28,
                ),
              ),
            ),
      titlePadding: EdgeInsets.fromLTRB(24, compact ? 24 : 16, 24, 0),
      title:
          Text('超分辨率', textAlign: compact ? TextAlign.start : TextAlign.center),
      titleTextStyle: theme.textTheme.headlineSmall?.copyWith(
        color: colors.onSurface,
        fontWeight: FontWeight.w600,
      ),
      contentPadding: const EdgeInsets.fromLTRB(24, 20, 24, 24),
      content: SizedBox(
        width: 392,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _GroupHeader(
              title: '档位',
              entries: [
                for (final mode in SuperResolutionMode.values)
                  if (mode.description != null) (mode.label, mode.description!),
              ],
            ),
            const SizedBox(height: 8),
            ConnectedButtonGroup<SuperResolutionMode>(
              color: colors.surfaceContainerHighest,
              segments: [
                for (final mode in SuperResolutionMode.values)
                  ButtonSegment(value: mode, label: Text(mode.label)),
              ],
              selected: _mode,
              onSelected: (mode) => setState(() => _mode = mode),
            ),
            AnimatedSize(
              duration: const Duration(milliseconds: 250),
              curve: Curves.easeInOutCubic,
              alignment: Alignment.topCenter,
              child: _showWarning
                  ? Padding(
                      padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
                      child: Row(
                        spacing: 8,
                        children: [
                          Icon(
                            Icons.warning_amber_rounded,
                            size: 16,
                            color: colors.onSurfaceVariant,
                          ),
                          Expanded(
                            child: Text(
                              '图形性能不足时可能卡顿',
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: colors.onSurfaceVariant,
                              ),
                            ),
                          ),
                        ],
                      ),
                    )
                  : const SizedBox.shrink(),
            ),
            if (SuperResolutionShader.selectable) ...[
              const SizedBox(height: 20),
              _GroupHeader(
                title: '着色器',
                entries: [
                  for (final shader in SuperResolutionShader.values)
                    (shader.label, shader.description),
                ],
              ),
              const SizedBox(height: 8),
              ConnectedButtonGroup<SuperResolutionShader>(
                color: colors.surfaceContainerHighest,
                segments: [
                  for (final shader in SuperResolutionShader.values)
                    ButtonSegment(value: shader, label: Text(shader.label)),
                ],
                selected: _shader,
                onSelected: (shader) => setState(() => _shader = shader),
              ),
            ],
          ],
        ),
      ),
      actionsPadding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
      actionsOverflowButtonSpacing: 8,
      actions: [
        TextButton(
          style: buttonStyle,
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(
          style: buttonStyle,
          onPressed: () => Navigator.of(context)
              .pop<SuperResolutionSelection>((_mode, _shader)),
          child: const Text('应用'),
        ),
      ],
    );
  }
}

class _GroupHeader extends StatelessWidget {
  const _GroupHeader({required this.title, required this.entries});

  final String title;
  final List<(String, String)> entries;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Row(
      children: [
        SectionHeader(title: Text(title)),
        const SizedBox(width: 4),
        Tooltip(
          triggerMode: TooltipTriggerMode.tap,
          mouseCursor: SystemMouseCursors.help,
          positionDelegate: _richTooltipPosition,
          showDuration: const Duration(seconds: 5),
          constraints: const BoxConstraints(maxWidth: 312),
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          decoration: BoxDecoration(
            color: colors.surfaceContainer,
            borderRadius: BorderRadius.circular(12),
            boxShadow: kElevationToShadow[3],
          ),
          richMessage: TextSpan(
            children: [
              for (final (index, (label, description)) in entries.indexed) ...[
                if (index > 0)
                  const TextSpan(text: '\n\n', style: TextStyle(fontSize: 6)),
                TextSpan(
                  text: '$label\n',
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: colors.onSurface,
                  ),
                ),
                TextSpan(
                  text: description,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ],
            ],
          ),
          child: SizedBox.square(
            dimension: 32,
            child: Icon(
              Icons.help_outline_rounded,
              size: 18,
              color: colors.onSurfaceVariant,
            ),
          ),
        ),
      ],
    );
  }
}

// Compose rich tooltip placement: start-aligned, above the anchor if it fits.
Offset _richTooltipPosition(TooltipPositionContext context) {
  const spacing = 4.0;
  final anchor = Rect.fromCenter(
    center: context.target,
    width: context.targetSize.width,
    height: context.targetSize.height,
  );
  final size = context.tooltipSize;
  var x = anchor.left;
  if (x + size.width > context.overlaySize.width) {
    x = anchor.right - size.width;
  }
  var y = anchor.top - size.height - spacing;
  if (y < 0) {
    y = anchor.bottom + spacing;
  }
  return Offset(x, y);
}
