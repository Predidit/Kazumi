import 'package:card_settings_ui/card_settings_ui.dart';
import 'package:card_settings_ui/tile/settings_tile_info.dart';
import 'package:flutter/material.dart';

/// A text input tile styled consistently with `card_settings_ui`'s
/// [SettingsTile], usable directly inside [SettingsSection.tiles].
class SettingsTextFieldTile extends AbstractSettingsTile {
  const SettingsTextFieldTile({
    super.key,
    required this.label,
    this.controller,
    this.errorText,
    this.suffixIcon,
    this.obscureText = false,
    this.enabled = true,
    this.keyboardType,
    this.textInputAction,
    this.validator,
    this.onChanged,
    this.onSubmitted,
  });

  final TextEditingController? controller;
  final String label;
  final String? errorText;
  final Widget? suffixIcon;
  final bool obscureText;
  final bool enabled;
  final TextInputType? keyboardType;
  final TextInputAction? textInputAction;
  final FormFieldValidator<String>? validator;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;

  @override
  Widget build(BuildContext context) {
    final settingsTileInfo = SettingsTileInfo.of(context);
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Column(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(settingsTileInfo.isTopTile ? 20 : 3),
            bottom: Radius.circular(settingsTileInfo.isBottomTile ? 20 : 3),
          ),
          child: Material(
            color: theme.brightness == Brightness.light
                ? colorScheme.surfaceContainerLowest
                : colorScheme.surfaceContainerHigh,
            child: TextFormField(
              controller: controller,
              enabled: enabled,
              obscureText: obscureText,
              autocorrect: false,
              enableSuggestions: false,
              keyboardType: keyboardType,
              textInputAction: textInputAction,
              validator: validator,
              forceErrorText: errorText,
              errorBuilder: (context, message) => Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(message),
              ),
              onChanged: onChanged,
              onFieldSubmitted: onSubmitted,
              style: TextStyle(
                color: enabled ? colorScheme.onSurface : theme.disabledColor,
                fontWeight: FontWeight.w500,
                fontSize: 15,
              ),
              decoration: InputDecoration(
                labelText: label,
                labelStyle: TextStyle(
                  color: enabled ? theme.hintColor : theme.disabledColor,
                  fontWeight: FontWeight.w500,
                  fontSize: 16,
                ),
                floatingLabelStyle: WidgetStateTextStyle.resolveWith((states) {
                  final Color color;
                  if (!enabled) {
                    color = theme.disabledColor;
                  } else if (states.contains(WidgetState.error)) {
                    color = colorScheme.error;
                  } else if (states.contains(WidgetState.focused)) {
                    color = colorScheme.primary;
                  } else {
                    color = theme.hintColor;
                  }
                  return TextStyle(
                    color: color,
                    fontWeight: FontWeight.w500,
                    // InputDecorator scales floating labels by 0.75 (~13.5px).
                    fontSize: 18,
                  );
                }),
                suffixIcon: suffixIcon == null
                    ? null
                    : Padding(
                        padding: const EdgeInsets.only(right: 4),
                        child: suffixIcon!,
                      ),
                filled: false,
                border: InputBorder.none,
                visualDensity: VisualDensity.standard,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 17,
                ),
              ),
            ),
          ),
        ),
        if (settingsTileInfo.needDivider) const SizedBox(height: 2),
      ],
    );
  }
}
