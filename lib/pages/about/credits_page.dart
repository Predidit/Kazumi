import 'package:card_settings_ui/card_settings_ui.dart';
import 'package:flutter/material.dart';

import 'package:kazumi/bean/settings/settings_detail_actions.dart';
import 'package:kazumi/pages/about/about_widgets.dart';
import 'package:kazumi/request/config/api_endpoints.dart';

class CreditsPage extends StatelessWidget {
  const CreditsPage({super.key});

  @override
  Widget build(BuildContext context) => SettingsDetailScaffold(
        title: const Text('致谢'),
        actions: settingsDetailActions(context),
        body: SettingsList(
          maxWidth: 1000,
          sections: [
            SettingsSection(
              tiles: [
                aboutLinkTile(
                  context,
                  icon: Icons.people_outline_rounded,
                  title: '贡献者',
                  url: '${ApiEndpoints.sourceUrl}/graphs/contributors',
                ),
                aboutLinkTile(
                  context,
                  icon: Icons.brush_rounded,
                  title: '图标作者',
                  subtitle: 'Pixiv',
                  url: ApiEndpoints.iconUrl,
                ),
              ],
            ),
            SettingsSection(
              title: const Text('服务'),
              tiles: [
                aboutLinkTile(
                  context,
                  icon: Icons.menu_book_rounded,
                  title: 'Bangumi',
                  subtitle: '番剧信息',
                  url: ApiEndpoints.bangumiIndex,
                ),
                aboutLinkTile(
                  context,
                  icon: Icons.subtitles_rounded,
                  title: '弹弹play',
                  subtitle: '弹幕',
                  url: ApiEndpoints.dandanIndex,
                ),
                aboutLinkTile(
                  context,
                  icon: Icons.image_search_rounded,
                  title: 'trace.moe',
                  subtitle: '以图搜番',
                  url: 'https://trace.moe',
                ),
              ],
            ),
            SettingsSection(
              title: const Text('开源项目'),
              tiles: [
                aboutLinkTile(
                  context,
                  icon: Icons.flutter_dash_rounded,
                  title: 'Flutter',
                  subtitle: '应用框架',
                  url: 'https://flutter.dev',
                ),
                aboutLinkTile(
                  context,
                  icon: Icons.play_circle_outline_rounded,
                  title: 'media-kit',
                  subtitle: '视频播放',
                  url: 'https://github.com/media-kit/media-kit',
                ),
                aboutLinkTile(
                  context,
                  icon: Icons.auto_awesome_rounded,
                  title: 'Anime4K',
                  subtitle: '实时超分辨率',
                  url: 'https://github.com/bloc97/Anime4K',
                ),
                aboutLinkTile(
                  context,
                  icon: Icons.sync_rounded,
                  title: 'Syncplay',
                  subtitle: '播放同步',
                  url: 'https://github.com/Syncplay/syncplay',
                ),
                aboutLinkTile(
                  context,
                  icon: Icons.account_tree_rounded,
                  title: 'XpathSelector',
                  subtitle: 'XPath 解析',
                  url: 'https://github.com/simonkimi/xpath_selector',
                ),
                aboutLinkTile(
                  context,
                  icon: Icons.video_settings_rounded,
                  title: 'avbuild',
                  subtitle: '非标准视频流支持',
                  url: 'https://github.com/wang-bin/avbuild',
                ),
                aboutLinkTile(
                  context,
                  icon: Icons.storage_rounded,
                  title: 'Hive CE',
                  subtitle: '本地存储',
                  url: 'https://github.com/IO-Design-Team/hive_ce',
                ),
              ],
            ),
          ],
        ),
      );
}
