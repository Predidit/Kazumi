import 'package:flutter/material.dart';
import 'package:flutter_mobx/flutter_mobx.dart';
import 'package:flutter_modular/flutter_modular.dart';
import 'package:kazumi/bean/settings/settings_detail_scaffold.dart';
import 'package:kazumi/bean/widget/content_section.dart';
import 'package:kazumi/bean/widget/loading_indicator.dart';
import 'package:kazumi/bean/widget/split_list_row.dart';
import 'package:kazumi/bean/widget/state_presentation.dart';
import 'package:kazumi/pages/plugin_editor/plugin_update_actions.dart';
import 'package:kazumi/pages/plugin_editor/rule_dialogs.dart';
import 'package:kazumi/pages/plugin_editor/rule_management_widgets.dart';
import 'package:kazumi/plugins/plugins.dart';
import 'package:kazumi/plugins/plugins_controller.dart';

class PluginDetailPage extends StatelessWidget {
  const PluginDetailPage({
    super.key,
    required this.name,
    required this.controller,
  });

  final String name;
  final PluginsController controller;

  @override
  Widget build(BuildContext context) => SettingsDetailScaffold(
        title: const SizedBox.shrink(),
        body: SingleChildScrollView(
          child: PluginDetailView(
            name: name,
            controller: controller,
            onDeleted: context.pop,
          ),
        ),
      );
}

class PluginDetailView extends StatefulWidget {
  const PluginDetailView({
    super.key,
    required this.name,
    required this.controller,
    this.onDeleted,
  });

  final String name;
  final PluginsController controller;
  final VoidCallback? onDeleted;

  @override
  State<PluginDetailView> createState() => _PluginDetailViewState();
}

class _PluginDetailViewState extends State<PluginDetailView> {
  bool _updating = false;

  PluginsController get _controller => widget.controller;

  Future<void> _update() async {
    if (_updating) return;
    setState(() => _updating = true);
    await updatePluginWithFeedback(_controller, widget.name, installing: false);
    if (mounted) setState(() => _updating = false);
  }

  Future<void> _delete(Plugin plugin) async {
    final names = {plugin.name};
    if (!await confirmRuleDeletion(context, names)) return;
    final removed = await removePluginsWithFeedback(_controller, names);
    if (removed && mounted) widget.onDeleted?.call();
  }

  @override
  Widget build(BuildContext context) => Observer(builder: (context) {
        final plugin = _controller.pluginNamed(widget.name);
        if (plugin == null) return const SizedBox.shrink();
        final updatable = _controller.pluginUpdateStatus(plugin) ==
            PluginUpdateAvailability.updatable;
        final latest = updatable
            ? _controller.catalogItemNamed(plugin.name)?.version
            : null;
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _buildIdentity(plugin),
                  const SizedBox(height: 28),
                  _buildActions(plugin, updatable),
                  const SizedBox(height: 28),
                  _buildFacts(plugin, latest),
                  const SizedBox(height: 28),
                  _buildSettings(plugin),
                ],
              ),
            ),
          ),
        );
      });

  Widget _buildIdentity(Plugin plugin) {
    final colors = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return Column(children: [
      RuleAvatar(name: plugin.name, size: 128),
      const SizedBox(height: 20),
      Text(
        plugin.name,
        textAlign: TextAlign.center,
        style: text.displaySmall?.copyWith(fontWeight: FontWeight.w700),
      ),
      if (plugin.baseUrl.isNotEmpty) ...[
        const SizedBox(height: 4),
        SelectableText(
          ruleHostOf(plugin.baseUrl),
          textAlign: TextAlign.center,
          style: text.bodyLarge?.copyWith(color: colors.onSurfaceVariant),
        ),
      ],
    ]);
  }

  Widget _buildActions(Plugin plugin, bool updatable) {
    final colors = Theme.of(context).colorScheme;
    final largeText = MediaQuery.textScalerOf(context).scale(14) > 20;
    final style = StateActionButton.styleOf(context, medium: true).copyWith(
      visualDensity: VisualDensity.standard,
      padding:
          const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 12)),
    );
    Widget button(
      String label,
      IconData icon,
      VoidCallback? onPressed, {
      bool primary = false,
      bool busy = false,
    }) {
      final build = primary ? FilledButton.icon : FilledButton.tonalIcon;
      return SpringButtonShape(
        style: style,
        builder: (style, states) => build(
          style: style,
          statesController: states,
          onPressed: onPressed,
          icon: busy
              ? const LoadingIndicator(size: 24)
              : largeText
                  ? null
                  : Icon(icon),
          label: Text(label),
        ),
      );
    }

    Widget iconButton(String tooltip, IconData icon, VoidCallback onPressed,
            {Color? foreground}) =>
        IconButton.filledTonal(
          tooltip: tooltip,
          style: IconButton.styleFrom(
            fixedSize: const Size.square(56),
            visualDensity: VisualDensity.standard,
            backgroundColor: colors.surfaceContainerHigh,
            foregroundColor: foreground ?? colors.onSurfaceVariant,
          ),
          onPressed: onPressed,
          icon: Icon(icon),
        );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [
        if (updatable)
          button(
            _updating ? '更新中' : '更新',
            Icons.sync_rounded,
            _updating ? null : _update,
            primary: true,
            busy: _updating,
          ),
        Row(spacing: 8, children: [
          Expanded(
            child: button(
              '测试',
              Icons.play_arrow_rounded,
              () =>
                  context.pushNamed('/settings/plugin/test', arguments: plugin),
              primary: !updatable,
            ),
          ),
          Expanded(
            child: button(
              '编辑',
              Icons.edit_rounded,
              () => context.pushNamed('/settings/plugin/editor',
                  arguments: plugin),
            ),
          ),
          iconButton('分享规则', Icons.ios_share_rounded,
              () => showRuleShareDialog(context, plugin)),
          iconButton('删除规则', Icons.delete_rounded, () => _delete(plugin),
              foreground: colors.error),
        ]),
      ],
    );
  }

  Widget _buildFacts(Plugin plugin, String? latest) {
    final facts = [
      (
        latest == null ? '版本' : '可更新到 $latest',
        plugin.version.isEmpty ? '未知' : plugin.version
      ),
      ('搜索', RuleModeText.labelOf(plugin.searchMode)),
      ('选集', RuleModeText.labelOf(plugin.chapterMode)),
    ];
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: splitListRowGap,
        children: [
          for (final (index, (label, value)) in facts.indexed)
            Expanded(
              child: _Fact(
                label: label,
                value: value,
                first: index == 0,
                last: index == facts.length - 1,
                highlighted: index == 0 && latest != null,
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildOrderRow(Plugin plugin) {
    final index = _controller.pluginList.indexOf(plugin);
    return _SettingRow(
      label: '展示顺序',
      value: '${index + 1} / ${_controller.pluginList.length}',
      actions: [
        IconButton(
          tooltip: '上移',
          onPressed: index == 0
              ? null
              : () => reorderPluginWithFeedback(_controller, index, index - 1),
          icon: const Icon(Icons.arrow_upward_rounded),
        ),
        IconButton(
          tooltip: '下移',
          onPressed: index == _controller.pluginList.length - 1
              ? null
              : () => reorderPluginWithFeedback(_controller, index, index + 1),
          icon: const Icon(Icons.arrow_downward_rounded),
        ),
      ],
    );
  }

  Widget _buildSettings(Plugin plugin) {
    final captcha = plugin.antiCrawlerConfig;
    return ContentSection.group(title: '播放', children: [
      _buildOrderRow(plugin),
      for (final (label, value) in [
        ('广告过滤', plugin.adBlocker ? '开' : '关'),
        (
          '反反爬虫',
          captcha.enabled ? CaptchaTypeText.labelOf(captcha.captchaType) : '关'
        ),
        ('解析器', plugin.useLegacyParser ? '简易' : '现代'),
        ('User-Agent', plugin.userAgent.isEmpty ? '默认' : plugin.userAgent),
        ('Referer', plugin.referer.isEmpty ? '默认' : plugin.referer),
      ])
        _SettingRow(label: label, value: value),
    ]);
  }
}

class _Fact extends StatelessWidget {
  const _Fact({
    required this.label,
    required this.value,
    required this.first,
    required this.last,
    required this.highlighted,
  });

  final String label;
  final String value;
  final bool first;
  final bool last;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final colors = Theme.of(context).colorScheme;
    final foreground =
        highlighted ? colors.onPrimaryContainer : colors.onSurface;
    return MergeSemantics(
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: highlighted
              ? colors.primaryContainer
              : colors.surfaceContainerLow,
          borderRadius: BorderRadiusDirectional.horizontal(
            start: Radius.circular(first ? 16 : 4),
            end: Radius.circular(last ? 16 : 4),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          spacing: 8,
          children: [
            Text(
              label,
              style: text.labelMedium
                  ?.copyWith(color: foreground.withValues(alpha: 0.8)),
            ),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                value,
                style: text.headlineSmall
                    ?.copyWith(color: foreground, fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SettingRow extends StatelessWidget {
  const _SettingRow({
    required this.label,
    required this.value,
    this.actions = const [],
  });

  final String label;
  final String value;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding:
          EdgeInsetsDirectional.only(start: 16, end: actions.isEmpty ? 16 : 4),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 56),
        child: Row(children: [
          Text(label, style: text.bodyLarge),
          const SizedBox(width: 24),
          Expanded(
            child: Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.end,
              style: text.bodyMedium?.copyWith(color: colors.onSurfaceVariant),
            ),
          ),
          if (actions.isNotEmpty) const SizedBox(width: 4),
          ...actions,
        ]),
      ),
    );
  }
}
