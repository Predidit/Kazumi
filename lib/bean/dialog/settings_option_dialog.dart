import 'dart:async';

import 'package:card_settings_ui/card_settings_ui.dart';
import 'package:flutter/material.dart';
import 'package:kazumi/bean/dialog/dialog_helper.dart';

class SettingsOption<T> {
  const SettingsOption({
    required this.value,
    required this.title,
    this.description,
    this.leading,
  });

  final T value;
  final String title;
  final String? description;
  final Widget? leading;
}

/// Builds a [SettingsTile.navigation] that opens [showSettingsOptionDialog]
/// when tapped and invokes [onChanged] when a different value is selected.
SettingsTile settingsOptionTile<T>({
  required String title,
  required T value,
  required Map<T, String> options,
  required FutureOr<void> Function(T value) onChanged,
  String? description,
  Map<T, String> optionDescriptions = const {},
  Widget? leading,
  String fallbackLabel = '',
  String? footerText,
  String cancelLabel = '取消',
  bool enabled = true,
}) {
  return SettingsTile.navigation(
    leading: leading,
    title: Text(title),
    description: description == null ? null : Text(description),
    value: Text(options[value] ?? fallbackLabel),
    enabled: enabled && options.isNotEmpty,
    onPressed: (context) async {
      final selected = await showSettingsOptionDialog<T>(
        context,
        title: title,
        groupValue: value,
        footerText: footerText,
        cancelLabel: cancelLabel,
        options: [
          for (final entry in options.entries)
            SettingsOption<T>(
              value: entry.key,
              title: entry.value,
              description: optionDescriptions[entry.key],
            ),
        ],
      );
      if (selected == null || selected == value || !context.mounted) return;
      await onChanged(selected);
    },
  );
}

/// Shows a single-choice settings dialog backed by [SettingsTile.radioTile].
Future<T?> showSettingsOptionDialog<T>(
  BuildContext context, {
  required String title,
  required T groupValue,
  required List<SettingsOption<T>> options,
  String? footerText,
  String cancelLabel = '取消',
}) {
  return KazumiDialog.show<T>(
    context: context,
    builder: (dialogContext) {
      final theme = Theme.of(dialogContext);
      final colors = theme.colorScheme;
      return AlertDialog(
        backgroundColor: theme.brightness == Brightness.dark
            ? colors.surfaceContainerLow
            : null,
        title: Text(title),
        scrollable: true,
        content: SizedBox(
          width: 440,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SettingsSection(
                margin: EdgeInsetsDirectional.zero,
                tiles: [
                  for (final option in options)
                    SettingsTile<T>.radioTile(
                      leading: option.leading,
                      title: Text(option.title),
                      description: option.description == null
                          ? null
                          : Text(option.description!),
                      radioValue: option.value,
                      groupValue: groupValue,
                      onChanged: (value) {
                        if (value != null) {
                          KazumiDialog.dismiss<T>(
                            context: dialogContext,
                            popWith: value,
                          );
                        }
                      },
                    ),
                ],
              ),
              if (footerText != null) ...[
                const SizedBox(height: 16),
                Text(
                  footerText,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => KazumiDialog.dismiss(context: dialogContext),
            child: Text(cancelLabel),
          ),
        ],
      );
    },
  );
}
