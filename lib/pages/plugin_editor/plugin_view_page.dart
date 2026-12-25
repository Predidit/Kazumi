import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_mobx/flutter_mobx.dart';
import 'package:flutter_modular/flutter_modular.dart';
import 'package:kazumi/bean/dialog/dialog_helper.dart';
import 'package:kazumi/bean/settings/settings_large_app_bar.dart';
import 'package:kazumi/bean/widget/empty_state_widget.dart';
import 'package:kazumi/bean/widget/fab_menu.dart';
import 'package:kazumi/bean/widget/floating_toolbar.dart';
import 'package:kazumi/bean/widget/loading_indicator.dart';
import 'package:kazumi/bean/widget/split_list_row.dart';
import 'package:kazumi/bean/widget/state_presentation.dart';
import 'package:kazumi/pages/plugin_editor/plugin_detail_view.dart';
import 'package:kazumi/pages/plugin_editor/plugin_update_actions.dart';
import 'package:kazumi/pages/plugin_editor/rule_dialogs.dart';
import 'package:kazumi/pages/plugin_editor/rule_management_widgets.dart';
import 'package:kazumi/plugins/plugins.dart';
import 'package:kazumi/plugins/plugins_controller.dart';
import 'package:kazumi/services/logging/logger.dart';
import 'package:kazumi/services/plugin/plugin_import_parser.dart';
import 'package:material_new_shapes/material_new_shapes.dart';

class PluginViewPage extends StatefulWidget {
  const PluginViewPage({super.key, required this.controller});
  final PluginsController controller;

  @override
  State<PluginViewPage> createState() => _PluginViewPageState();
}

class _PluginViewPageState extends State<PluginViewPage> {
  PluginsController get _controller => widget.controller;
  final _search = TextEditingController();
  final Set<String> _selectedKeys = {};
  bool _searching = false;
  bool _selecting = false;
  bool _updating = false;
  bool _deleting = false;
  bool _catalogFailed = false;
  String? _detailName;

  @override
  void initState() {
    super.initState();
    unawaited(_loadUpdateStatus());
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _loadUpdateStatus() async {
    try {
      await _controller.ensurePluginCatalog();
      if (mounted) setState(() => _catalogFailed = false);
    } catch (_) {
      if (mounted) setState(() => _catalogFailed = true);
    }
  }

  Future<void> _updateAll() async {
    if (_updating) return;
    setState(() => _updating = true);
    await updateAllPluginsWithFeedback(_controller, ensureCatalog: true);
    if (mounted) {
      setState(() {
        _updating = false;
        _catalogFailed = !_controller.isPluginCatalogFresh;
      });
    }
  }

  Future<void> _importFromClipboard() async {
    String? initialValue;
    try {
      initialValue = (await Clipboard.getData(Clipboard.kTextPlain))?.text;
    } catch (_) {
      initialValue = null;
    }
    if (mounted) {
      await showRuleImportDialog(context, _controller,
          initialValue: initialValue ?? '');
    }
  }

  Future<void> _importFromFile() async {
    try {
      final result = await FilePicker.platform.pickFiles(
          type: FileType.custom,
          allowedExtensions: const ['json'],
          withData: true);
      if (result == null) return;
      final file = result.files.single;
      final bytes = file.bytes ??
          (file.path == null ? null : await File(file.path!).readAsBytes());
      if (bytes == null) throw const FileSystemException('无法读取所选文件');
      final parsed = PluginImportParser.parse(utf8.decode(bytes));
      if (parsed.plugins.isEmpty) {
        KazumiDialog.showToast(
            message: parsed.failures.isEmpty
                ? '文件中没有可导入的规则'
                : parsed.failures.first);
        return;
      }
      await _controller.updatePlugins(parsed.plugins);
      KazumiDialog.showToast(
          message: '已导入 ${parsed.plugins.length} 条规则，'
              '跳过重复 ${parsed.duplicateCount} 条，失败 ${parsed.failureCount} 条');
    } catch (error, stackTrace) {
      KazumiLogger().e('Plugin: failed to import rules from file',
          error: error, stackTrace: stackTrace);
      KazumiDialog.showToast(message: '导入规则文件失败：$error');
    }
  }

  void _leaveSelection() => setState(() {
        _selecting = false;
        _selectedKeys.clear();
      });

  bool _isSelected(Plugin plugin) =>
      _selectedKeys.contains(pluginNameKey(plugin.name));

  Set<String> get _selectedNames => {
        for (final plugin in _controller.pluginList)
          if (_isSelected(plugin)) plugin.name,
      };

  void _toggleSelection(Plugin plugin) => setState(() {
        final key = pluginNameKey(plugin.name);
        if (!_selectedKeys.add(key)) _selectedKeys.remove(key);
      });

  Future<void> _deleteSelected() async {
    final names = _selectedNames;
    if (!await confirmRuleDeletion(context, names) || !mounted) return;
    setState(() => _deleting = true);
    final removed = await removePluginsWithFeedback(_controller, names);
    if (!mounted) return;
    setState(() => _deleting = false);
    if (removed) _leaveSelection();
  }

  void _toggleSelectAll(List<Plugin> visible) => setState(() {
        final keys = visible.map((plugin) => pluginNameKey(plugin.name));
        if (_selectedKeys.containsAll(keys)) {
          _selectedKeys.removeAll(keys);
        } else {
          _selectedKeys.addAll(keys);
        }
      });

  void _leaveSearch() => setState(() {
        _searching = false;
        _search.clear();
      });

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: !_selecting && !_searching,
        onPopInvokedWithResult: (didPop, _) {
          if (didPop) return;
          _selecting ? _leaveSelection() : _leaveSearch();
        },
        child: LayoutBuilder(
          builder: (context, constraints) => Observer(builder: (context) {
            final all = _controller.pluginList.toList();
            if (all.isEmpty || !RuleTwoPane.fits(constraints)) {
              return _buildList(all);
            }
            final current = _controller.pluginNamed(_detailName ?? '')?.name ??
                all.first.name;
            return RuleTwoPane(
              leading: _buildList(all, current: current),
              detail: SingleChildScrollView(
                key: ValueKey(current),
                child: PluginDetailView(name: current, controller: _controller),
              ),
            );
          }),
        ),
      );

  /// [current] is the rule in the detail pane, null without one.
  Widget _buildList(List<Plugin> all, {String? current}) {
    final colors = Theme.of(context).colorScheme;
    final updates = all
        .where((plugin) =>
            _controller.pluginUpdateStatus(plugin) ==
            PluginUpdateAvailability.updatable)
        .toList();
    final query = _search.text.trim().toLowerCase();
    final visible = all
        .where((plugin) =>
            plugin.name.toLowerCase().contains(query) ||
            plugin.baseUrl.toLowerCase().contains(query))
        .toList();
    final canReorder = query.isEmpty && !_selecting;
    return Scaffold(
      floatingActionButtonLocation: _selecting
          ? FloatingActionButtonLocation.centerFloat
          : FloatingActionButtonLocation.endFloat,
      floatingActionButton: _selecting
          ? _buildSelectionToolbar(visible)
          : FabMenu(tooltip: '添加规则', items: [
              FabMenuItem(
                icon: Icons.edit_note_rounded,
                label: '新建规则',
                onPressed: () => context.pushNamed('/settings/plugin/editor',
                    arguments: Plugin.fromTemplate()),
              ),
              FabMenuItem(
                icon: Icons.file_open_rounded,
                label: '从文件导入',
                onPressed: _importFromFile,
              ),
              FabMenuItem(
                icon: Icons.content_paste_rounded,
                label: '从剪贴板导入',
                onPressed: _importFromClipboard,
              ),
              FabMenuItem(
                icon: Icons.storefront_rounded,
                label: '规则仓库',
                onPressed: () => context.pushNamed('/settings/plugin/shop'),
              ),
            ]),
      body: CustomScrollView(slivers: [
        SettingsLargeAppBar(
          title: '规则管理',
          subtitle: all.isEmpty
              ? null
              : [
                  '${all.length} 个播放来源',
                  if (updates.isNotEmpty) '${updates.length} 个可更新',
                ].join(' · '),
          searchField: _searching
              ? RuleSearchField(
                  controller: _search,
                  hint: '搜索规则',
                  onChanged: (_) => setState(() {}),
                  onClose: _leaveSearch,
                )
              : null,
          actions: [
            if (!_searching && all.isNotEmpty) ...[
              IconButton(
                tooltip: '搜索规则',
                onPressed: () => setState(() => _searching = true),
                icon: const Icon(Icons.search_rounded),
              ),
              IconButton(
                tooltip: _selecting ? '退出多选' : '批量选择',
                isSelected: _selecting,
                onPressed: _selecting
                    ? _leaveSelection
                    : () => setState(() => _selecting = true),
                icon: const Icon(Icons.checklist_rounded),
              ),
            ],
          ],
        ),
        SliverToBoxAdapter(
          child: AnimatedSize(
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : const Duration(milliseconds: 300),
            curve: Curves.easeInOutCubicEmphasized,
            alignment: Alignment.topCenter,
            child: _searching || (updates.isEmpty && !_catalogFailed)
                ? SizedBox(width: double.infinity, height: _searching ? 8 : 0)
                : Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                    child: _buildUpdateRow(updates, primary: current == null),
                  ),
          ),
        ),
        if (visible.isEmpty)
          SliverFillRemaining(
            hasScrollBody: false,
            child: all.isEmpty
                ? GeneralEmptyState(
                    icon: Icons.extension_rounded,
                    title: '还没有安装规则',
                    actions: [
                      StateActionButton(
                        onPressed: () =>
                            context.pushNamed('/settings/plugin/shop'),
                        icon: Icons.storefront_rounded,
                        text: '浏览规则仓库',
                      ),
                    ],
                  )
                : const GeneralEmptyState(
                    icon: Icons.search_off_rounded, title: '没有匹配的规则'),
          )
        else
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 104),
            sliver: SliverReorderableList(
              itemCount: visible.length,
              proxyDecorator: (child, index, animation) => Material(
                elevation: 8,
                color: colors.surfaceContainerHigh,
                borderRadius: BorderRadius.circular(16),
                clipBehavior: Clip.antiAlias,
                child: child,
              ),
              onReorderItem: (oldIndex, newIndex) => unawaited(
                  reorderPluginWithFeedback(_controller, oldIndex, newIndex)),
              itemBuilder: (context, index) => Padding(
                key: ValueKey(visible[index].name),
                padding: const EdgeInsets.only(bottom: splitListRowGap),
                child: _buildRow(
                  visible[index],
                  index: index,
                  last: index == visible.length - 1,
                  canReorder: canReorder,
                  current: current,
                ),
              ),
            ),
          ),
      ]),
    );
  }

  Widget _buildUpdateRow(List<Plugin> updates, {required bool primary}) {
    final colors = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final failed = updates.isEmpty;
    return Row(spacing: 16, children: [
      StateIconBadge(
        icon: failed ? Icons.cloud_off_rounded : Icons.sync_rounded,
        shape: MaterialShapes.sunny,
        size: 56,
        iconSize: 24,
        backgroundColor:
            failed ? colors.surfaceContainerHighest : colors.primaryContainer,
        foregroundColor:
            failed ? colors.onSurfaceVariant : colors.onPrimaryContainer,
      ),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              failed ? '无法检查更新' : '${updates.length} 条规则可更新',
              style: text.titleMedium?.copyWith(fontWeight: FontWeight.w600),
            ),
            Text(
              failed
                  ? '已安装的规则仍可使用'
                  : updates.map((plugin) => plugin.name).join('、'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: text.bodyMedium?.copyWith(color: colors.onSurfaceVariant),
            ),
          ],
        ),
      ),
      if (failed)
        StateActionButton.tonal(onPressed: _loadUpdateStatus, text: '重试')
      else
        (primary ? FilledButton.new : FilledButton.tonal)(
          style: StateActionButton.styleOf(context),
          onPressed: _updating ? null : _updateAll,
          child:
              _updating ? const LoadingIndicator(size: 24) : const Text('更新'),
        ),
    ]);
  }

  Widget _buildRow(
    Plugin plugin, {
    required int index,
    required bool last,
    required bool canReorder,
    required String? current,
  }) {
    final colors = Theme.of(context).colorScheme;
    final name = plugin.name;
    final checked = _isSelected(plugin);
    final highlighted = _selecting ? checked : name == current;
    return SplitListRow(
      first: index == 0,
      last: last,
      selected: highlighted,
      onTap: _selecting
          ? () => _toggleSelection(plugin)
          : current != null
              ? () => setState(() => _detailName = name)
              : () =>
                  context.pushNamed('/settings/plugin/detail', arguments: name),
      onLongPress: _selecting
          ? null
          : () => setState(() {
                _selecting = true;
                _selectedKeys.add(pluginNameKey(name));
              }),
      child: Semantics(
        selected: highlighted,
        child: Padding(
          padding:
              EdgeInsetsDirectional.fromSTEB(16, 12, canReorder ? 4 : 16, 12),
          child: Row(children: [
            checked
                ? StateIconBadge(
                    icon: Icons.check_rounded,
                    shape: RuleAvatar.shapeOf(name),
                    size: 48,
                    iconSize: 24,
                    backgroundColor: colors.primary,
                    foregroundColor: colors.onPrimary,
                  )
                : RuleAvatar(
                    name: name,
                    size: 48,
                    color: highlighted ? colors.primary : null,
                    foreground: highlighted ? colors.onPrimary : null,
                  ),
            const SizedBox(width: 16),
            Expanded(
              child: RuleRowTitle(
                  name: name, subtitle: ruleHostOf(plugin.baseUrl)),
            ),
            if (_controller.validityTracker.isSearchValid(name))
              Tooltip(
                message: '搜索通过',
                child: Icon(Icons.verified_rounded,
                    size: 20, color: colors.tertiary),
              ),
            if (canReorder)
              Tooltip(
                message: '拖动排序',
                child: ReorderableDragStartListener(
                  index: index,
                  child: SizedBox.square(
                    dimension: 48,
                    child: Icon(Icons.drag_handle_rounded,
                        color: colors.onSurfaceVariant),
                  ),
                ),
              ),
          ]),
        ),
      ),
    );
  }

  Widget _buildSelectionToolbar(List<Plugin> visible) {
    final count = _selectedNames.length;
    return FloatingToolbar(
      vibrant: true,
      children: [
        IconButton(
          tooltip: '退出多选',
          onPressed: _leaveSelection,
          icon: const Icon(Icons.close_rounded),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Text('已选 $count 条'),
        ),
        IconButton(
          tooltip: visible.every(_isSelected) ? '取消全选' : '全选',
          onPressed: visible.isEmpty ? null : () => _toggleSelectAll(visible),
          icon: const Icon(Icons.select_all_rounded),
        ),
        IconButton(
          tooltip: '删除所选规则',
          onPressed: count == 0 || _deleting ? null : _deleteSelected,
          icon: const Icon(Icons.delete_rounded),
        ),
      ],
    );
  }
}
