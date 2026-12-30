import 'package:kazumi/modules/search/plugin_search_module.dart';
import 'package:kazumi/pages/info/info_controller.dart';
import 'package:kazumi/plugins/plugins.dart';
import 'package:kazumi/plugins/plugins_controller.dart';
import 'package:kazumi/services/logging/logger.dart';
import 'package:kazumi/services/plugin/rule_engine_models.dart';
import 'package:kazumi/utils/async_session.dart';

class PluginSearchService {
  PluginSearchService({
    required this.infoController,
    required this.pluginsController,
  });

  final InfoController infoController;
  final PluginsController pluginsController;
  final RuleCancelToken _cancelToken = RuleCancelToken();

  /// Per-plugin sessions so a replacement query (alias/manual search)
  /// invalidates the write-back of the still-running previous one.
  final Map<String, AsyncSessionOwner> _querySessions = {};
  bool _isCancelled = false;

  Future<void> querySource(String keyword, String pluginName) async {
    for (final plugin in pluginsController.pluginList) {
      if (plugin.name == pluginName) {
        infoController.pluginSearchResponseList.removeWhere(
          (response) => response.pluginName == pluginName,
        );
        infoController.pluginSearchStatus[pluginName] =
            PluginSearchStatus.pending;
        await _queryPlugin(plugin, keyword);
        return;
      }
    }
  }

  /// Publishes the result page harvested by the captcha webview, skipping
  /// one network round trip. Returns false when the HTML does not parse
  /// into results; callers should fall back to [querySource].
  bool applyHarvestedSearchResult(String pluginName, String html) {
    if (_isCancelled) return false;
    for (final plugin in pluginsController.pluginList) {
      if (plugin.name != pluginName) continue;
      final result = plugin.parseHarvestedSearch(html);
      if (result == null) return false;
      infoController.pluginSearchResponseList.removeWhere(
        (response) => response.pluginName == pluginName,
      );
      infoController.pluginSearchStatus[pluginName] =
          PluginSearchStatus.success;
      pluginsController.validityTracker.markSearchValid(pluginName);
      infoController.pluginSearchResponseList.add(result);
      return true;
    }
    return false;
  }

  Future<void> queryAllSource(String keyword) async {
    infoController.pluginSearchResponseList.clear();
    infoController.pluginSearchStatus.clear();

    final plugins = List<Plugin>.of(pluginsController.pluginList);
    for (final plugin in plugins) {
      infoController.pluginSearchStatus[plugin.name] =
          PluginSearchStatus.pending;
    }
    await Future.wait(plugins.map((plugin) => _queryPlugin(plugin, keyword)));
  }

  Future<void> _queryPlugin(Plugin plugin, String keyword) async {
    if (_isCancelled) return;

    final session = _querySessions
        .putIfAbsent(plugin.name, AsyncSessionOwner.new)
        .begin();

    final fallbackKeyword = keyword.replaceAll(RegExp(r'\s+'), '');
    var searchKeyword = keyword;

    for (var attempt = 0; attempt < 2; attempt++) {
      try {
        final result = await plugin.queryBangumi(
          searchKeyword,
          shouldRethrow: true,
          cancelToken: _cancelToken,
        );

        if (_isCancelled || session.isStale) return;

        if (result.data.isNotEmpty) {
          infoController.pluginSearchStatus[plugin.name] =
              PluginSearchStatus.success;
          pluginsController.validityTracker.markSearchValid(plugin.name);
          infoController.pluginSearchResponseList.add(result);
          return;
        }
      } catch (error) {
        if (_isCancelled || session.isStale) return;

        if (error is! NoResultException) {
          if (attempt == 0) {
            _handleSearchError(plugin, error);
            return;
          }

          KazumiLogger().i(
            'PluginSearchService: fallback search failed for ${plugin.name}',
            error: error,
          );
          break;
        }
      }

      final canRetry =
          attempt == 0 &&
          fallbackKeyword.isNotEmpty &&
          fallbackKeyword != searchKeyword;

      if (canRetry) {
        searchKeyword = fallbackKeyword;
        continue;
      }
      break;
    }

    KazumiLogger().i(
      'PluginSearchService: no results for ${plugin.name}, '
      'keyword="$searchKeyword", fallback=${searchKeyword != keyword}',
    );
    infoController.pluginSearchStatus[plugin.name] =
        PluginSearchStatus.noResult;
  }

  void _handleSearchError(Plugin plugin, Object error) {
    if (error is CaptchaRequiredException) {
      KazumiLogger().i(
        'PluginSearchService: captcha required for ${error.pluginName}',
      );
      infoController.pluginSearchStatus[error.pluginName] =
          PluginSearchStatus.captcha;
      return;
    }
    final name = error is SearchErrorException ? error.pluginName : plugin.name;
    KazumiLogger().w('PluginSearchService: search error for $name');
    infoController.pluginSearchStatus[name] = PluginSearchStatus.error;
  }

  void cancel() {
    _isCancelled = true;
    _cancelToken.cancel();
  }
}
