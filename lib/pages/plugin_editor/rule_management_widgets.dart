import 'package:flutter/material.dart';
import 'package:kazumi/bean/widget/split_list_row.dart';
import 'package:kazumi/bean/widget/state_presentation.dart';
import 'package:kazumi/plugins/anti_crawler_config.dart';
import 'package:kazumi/plugins/api_rule_config.dart';
import 'package:material_new_shapes/material_new_shapes.dart';

abstract final class RuleModeText {
  static const xpath = 'XPath';
  static const api = 'API';

  static String labelOf(String mode) =>
      RuleMode.normalize(mode) == RuleMode.api ? api : xpath;
}

abstract final class CaptchaTypeText {
  static const image = '图片验证码';
  static const autoClick = '自动点击';
  static const script = '自定义脚本';

  static String labelOf(int type) => switch (type) {
        CaptchaType.imageCaptcha => image,
        CaptchaType.autoClickButton => autoClick,
        _ => script,
      };
}

String ruleHostOf(String url) {
  final host = Uri.tryParse(url)?.host ?? '';
  return host.isEmpty ? url : host;
}

/// List-detail layout for panes that [fits] accepts.
class RuleTwoPane extends StatelessWidget {
  const RuleTwoPane({super.key, required this.leading, required this.detail});

  final Widget leading;
  final Widget detail;

  static bool fits(BoxConstraints constraints) => constraints.maxWidth >= 720;

  @override
  Widget build(BuildContext context) => Scaffold(
        body: LayoutBuilder(
          builder: (context, constraints) => Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                width: (constraints.maxWidth * 0.42).clamp(320, 420),
                child: leading,
              ),
              Expanded(child: detail),
            ],
          ),
        ),
      );
}

class RuleRowTitle extends StatelessWidget {
  const RuleRowTitle({super.key, required this.name, required this.subtitle});

  final String name;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: text.titleMedium?.copyWith(
            fontWeight: FontWeight.w600,
            color: SplitListRow.contentColorOf(context, colors.onSurface),
          ),
        ),
        if (subtitle.isNotEmpty)
          Text(
            subtitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: text.bodyMedium?.copyWith(
              color:
                  SplitListRow.contentColorOf(context, colors.onSurfaceVariant),
            ),
          ),
      ],
    );
  }
}

class RuleAvatar extends StatelessWidget {
  const RuleAvatar({
    super.key,
    required this.name,
    required this.size,
    this.color,
    this.foreground,
  });

  final String name;
  final double size;
  final Color? color;
  final Color? foreground;

  static final _shapes = [
    MaterialShapes.cookie9Sided,
    MaterialShapes.clover8Leaf,
    MaterialShapes.sunny,
    MaterialShapes.cookie6Sided,
    MaterialShapes.pentagon,
    MaterialShapes.cookie4Sided,
  ];

  static RoundedPolygon shapeOf(String name) => _shapes[
      name.toLowerCase().codeUnits.fold(0, (a, b) => a + b) % _shapes.length];

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return ExcludeSemantics(
      child: ShapeBadge(
        shape: shapeOf(name),
        size: size,
        color: color ?? colors.tertiaryContainer,
        child: Text(
          name.characters.take(1).toUpperCase().string,
          textScaler: TextScaler.noScaling,
          style: text.titleLarge?.copyWith(
            fontSize: size * 0.42,
            height: 1,
            fontWeight: FontWeight.w700,
            color: foreground ?? colors.onTertiaryContainer,
          ),
        ),
      ),
    );
  }
}

class RuleSearchField extends StatelessWidget {
  const RuleSearchField({
    super.key,
    required this.controller,
    required this.hint,
    required this.onChanged,
    required this.onClose,
  });

  final TextEditingController controller;
  final String hint;
  final ValueChanged<String> onChanged;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
        valueListenable: controller,
        builder: (context, value, _) => SearchBar(
          controller: controller,
          autoFocus: true,
          hintText: hint,
          elevation: const WidgetStatePropertyAll(0),
          constraints: const BoxConstraints(minHeight: 48, maxWidth: 720),
          padding: const WidgetStatePropertyAll(
              EdgeInsetsDirectional.only(start: 16, end: 4)),
          textInputAction: TextInputAction.search,
          onChanged: onChanged,
          leading: const Icon(Icons.search_rounded),
          trailing: [
            IconButton(
              tooltip: value.text.isEmpty ? '退出搜索' : '清除搜索',
              onPressed: value.text.isEmpty
                  ? onClose
                  : () {
                      controller.clear();
                      onChanged('');
                    },
              icon: const Icon(Icons.close_rounded),
            ),
          ],
        ),
      );
}
