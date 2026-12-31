import 'package:card_settings_ui/card_settings_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_modular/flutter_modular.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:kazumi/bean/dialog/dialog_helper.dart';
import 'package:kazumi/bean/widget/state_presentation.dart';

void _showMessage(BuildContext context, String message) {
  KazumiDialog.showToast(context: context, message: message);
}

Future<void> openAboutLink(BuildContext context, String url) async {
  try {
    if (await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication)) {
      return;
    }
  } catch (_) {}
  if (context.mounted) _showMessage(context, '无法打开链接，请稍后重试');
}

class AboutContent extends StatelessWidget {
  const AboutContent({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1000),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: children,
              ),
            ),
          ),
        ),
      );
}

SettingsTile aboutLinkTile(
  BuildContext context, {
  required IconData icon,
  required String title,
  String? subtitle,
  String? url,
  String? route,
}) {
  assert((url != null) != (route != null));
  final colorScheme = Theme.of(context).colorScheme;
  return SettingsTile.navigation(
    leading: Container(
      width: 40,
      height: 40,
      decoration: BoxDecoration(
        color: colorScheme.secondaryContainer,
        shape: BoxShape.circle,
      ),
      child: Icon(
        icon,
        size: 24,
        color: colorScheme.onSecondaryContainer,
      ),
    ),
    title: Text(title),
    description: subtitle == null ? null : Text(subtitle),
    trailing: url != null
        ? Semantics(
            link: true,
            child: Icon(
              Icons.open_in_new_rounded,
              size: 20,
              semanticLabel: '外部链接',
              color: colorScheme.onSurfaceVariant,
            ),
          )
        : null,
    onPressed: (context) =>
        url != null ? openAboutLink(context, url) : context.pushNamed(route!),
  );
}

class CheckUpdateButton extends StatefulWidget {
  const CheckUpdateButton({super.key, required this.onCheckUpdate});

  final Future<bool> Function() onCheckUpdate;

  @override
  State<CheckUpdateButton> createState() => _CheckUpdateButtonState();
}

class _CheckUpdateButtonState extends State<CheckUpdateButton> {
  bool _checking = false;

  Future<void> _check() async {
    if (_checking) return;
    setState(() => _checking = true);
    try {
      await widget.onCheckUpdate();
    } catch (_) {
      if (mounted) _showMessage(context, '检查更新失败，请稍后重试');
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  @override
  Widget build(BuildContext context) => StateActionButton(
        onPressed: _checking ? null : _check,
        text: _checking ? '正在检查…' : '检查更新',
        reserveText: '正在检查…',
        icon: Icons.update_rounded,
      );
}
