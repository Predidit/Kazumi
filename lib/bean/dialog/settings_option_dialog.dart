import 'package:flutter/material.dart';
import 'package:kazumi/bean/dialog/dialog_helper.dart';
import 'package:kazumi/bean/settings/settings_list.dart';

class SettingsOption<T> {
  const SettingsOption({
    required this.value,
    required this.title,
    this.description,
  });

  final T value;
  final String title;
  final String? description;
}

Future<T?> showSettingsOptionDialog<T>(
  BuildContext context, {
  required String title,
  required T currentValue,
  required List<SettingsOption<T>> options,
  String? footer,
}) {
  return KazumiDialog.show<T>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(title),
      scrollable: true,
      content: SizedBox(
        width: 440,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SettingsRadioSection<T>(
              groupValue: currentValue,
              onChanged: (selected) {
                if (selected != null) {
                  Navigator.of(dialogContext).pop(selected);
                }
              },
              tiles: [
                for (final option in options)
                  SettingsTile<T>.radioTile(
                    radioValue: option.value,
                    title: Text(option.title),
                    description: option.description == null
                        ? null
                        : Text(option.description!),
                  ),
              ],
            ),
            if (footer != null) ...[
              const SizedBox(height: 16),
              Text(
                footer,
                style: Theme.of(dialogContext).textTheme.bodySmall?.copyWith(
                  color: Theme.of(dialogContext).colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(),
          child: const Text('取消'),
        ),
      ],
    ),
  );
}

class SettingsOptionTile<T> extends StatelessWidget {
  const SettingsOptionTile({
    super.key,
    required this.title,
    required this.value,
    required this.options,
    required this.onChanged,
    this.description,
    this.footer,
    this.fallbackLabel = '',
    this.enabled = true,
  });

  final String title;
  final Widget? description;
  final T value;
  final List<SettingsOption<T>> options;
  final ValueChanged<T> onChanged;
  final String? footer;
  final String fallbackLabel;
  final bool enabled;

  String get _currentLabel {
    for (final option in options) {
      if (option.value == value) {
        return option.title;
      }
    }
    return fallbackLabel;
  }

  @override
  Widget build(BuildContext context) {
    final isEnabled = enabled && options.isNotEmpty;
    return SettingsTile(
      title: Text(title),
      description: description,
      value: Text(_currentLabel),
      enabled: isEnabled,
      onPressed: (tileContext) async {
        final selected = await showSettingsOptionDialog<T>(
          tileContext,
          title: title,
          currentValue: value,
          options: options,
          footer: footer,
        );
        if (selected != null && selected != value) {
          onChanged(selected);
        }
      },
    );
  }
}
