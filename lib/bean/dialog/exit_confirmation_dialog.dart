import 'package:flutter/material.dart';
import 'package:kazumi/bean/widget/split_list_row.dart';
import 'package:kazumi/bean/widget/state_presentation.dart';
import 'package:kazumi/services/platform/tray_service.dart';

enum ExitDialogAction { exit, minimizeToTray }

class ExitDialogResult {
  const ExitDialogResult({
    required this.action,
    required this.rememberChoice,
  });

  final ExitDialogAction action;
  final bool rememberChoice;
}

class ExitConfirmationDialog extends StatefulWidget {
  const ExitConfirmationDialog({super.key});

  @override
  State<ExitConfirmationDialog> createState() => _ExitConfirmationDialogState();
}

class _ExitConfirmationDialogState extends State<ExitConfirmationDialog> {
  ExitDialogAction _action = TrayService.isSupported
      ? ExitDialogAction.minimizeToTray
      : ExitDialogAction.exit;
  bool _rememberChoice = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final buttonStyle = StateActionButton.styleOf(context);

    return AlertDialog(
      constraints: const BoxConstraints(minWidth: 280, maxWidth: 440),
      insetPadding: const EdgeInsets.all(24),
      backgroundColor: colors.surfaceContainerHigh,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
      clipBehavior: Clip.antiAlias,
      scrollable: true,
      iconPadding: const EdgeInsets.fromLTRB(24, 24, 24, 0),
      icon: Center(
        child: Container(
          width: 56,
          height: 56,
          decoration: BoxDecoration(
            color: colors.primaryContainer,
            borderRadius: BorderRadius.circular(20),
          ),
          child: Icon(
            Icons.exit_to_app_rounded,
            color: colors.onPrimaryContainer,
            size: 28,
          ),
        ),
      ),
      titlePadding: const EdgeInsets.fromLTRB(24, 16, 24, 0),
      title: const Text('关闭 Kazumi？', textAlign: TextAlign.center),
      titleTextStyle: theme.textTheme.headlineSmall?.copyWith(
        color: colors.onSurface,
        fontWeight: FontWeight.w600,
      ),
      contentPadding: const EdgeInsets.fromLTRB(24, 20, 24, 16),
      content: SizedBox(
        width: 392,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            RadioGroup<ExitDialogAction>(
              groupValue: _action,
              onChanged: (value) {
                if (value != null) setState(() => _action = value);
              },
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (TrayService.isSupported) ...[
                    _buildOption(ExitDialogAction.minimizeToTray, first: true),
                    const SizedBox(height: splitListRowGap),
                  ],
                  _buildOption(
                    ExitDialogAction.exit,
                    first: !TrayService.isSupported,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            CheckboxListTile(
              value: _rememberChoice,
              onChanged: (value) {
                setState(() => _rememberChoice = value ?? false);
              },
              controlAffinity: ListTileControlAffinity.leading,
              contentPadding: const EdgeInsets.symmetric(horizontal: 4),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
              title: Text('记住我的选择', style: theme.textTheme.bodyMedium),
            ),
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
          onPressed: () => Navigator.of(context).pop(
            ExitDialogResult(action: _action, rememberChoice: _rememberChoice),
          ),
          child: Text(
            switch (_action) {
              ExitDialogAction.minimizeToTray => '最小化至托盘',
              ExitDialogAction.exit => '退出',
            },
          ),
        ),
      ],
    );
  }

  Widget _buildOption(ExitDialogAction action, {required bool first}) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final (icon, title) = switch (action) {
      ExitDialogAction.minimizeToTray => (
          Icons.minimize_rounded,
          '最小化至托盘',
        ),
      ExitDialogAction.exit => (
          Icons.power_settings_new_rounded,
          '退出 Kazumi',
        ),
    };
    final selected = _action == action;

    return SplitListRow(
      first: first,
      last: action == ExitDialogAction.exit,
      selected: selected,
      child: Builder(builder: (context) {
        final foreground =
            SplitListRow.contentColorOf(context, colors.onSurface);
        return RadioListTile<ExitDialogAction>(
          value: action,
          selected: selected,
          statesController: SplitListRow.statesOf(context),
          activeColor: colors.onSecondaryContainer,
          controlAffinity: ListTileControlAffinity.trailing,
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          secondary: Icon(icon, color: foreground),
          title: Text(
            title,
            style: theme.textTheme.titleSmall?.copyWith(color: foreground),
          ),
        );
      }),
    );
  }
}
