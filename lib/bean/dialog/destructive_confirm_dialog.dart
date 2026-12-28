import 'package:flutter/material.dart';
import 'package:kazumi/bean/dialog/dialog_helper.dart';

/// Resolves to false when the dialog is dismissed.
Future<bool> showDestructiveConfirmDialog(
  BuildContext context, {
  required IconData icon,
  required String title,
  String? message,
  String cancelLabel = '取消',
  required String confirmLabel,
}) async =>
    await KazumiDialog.show<bool>(
      context: context,
      builder: (context) {
        final colors = Theme.of(context).colorScheme;
        return AlertDialog(
          scrollable: true,
          constraints: const BoxConstraints(minWidth: 280, maxWidth: 560),
          icon: Icon(icon),
          title: Text(title),
          content: message == null ? null : Text(message),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: Text(cancelLabel),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: colors.error,
                foregroundColor: colors.onError,
              ),
              onPressed: () => Navigator.of(context).pop(true),
              child: Text(confirmLabel),
            ),
          ],
        );
      },
    ) ??
    false;
