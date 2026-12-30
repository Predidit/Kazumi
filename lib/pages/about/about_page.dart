import 'package:card_settings_ui/card_settings_ui.dart';
import 'package:flutter/material.dart';

import 'package:kazumi/bean/settings/settings_detail_actions.dart';
import 'package:kazumi/pages/about/about_widgets.dart';
import 'package:kazumi/request/config/api_endpoints.dart';

class AboutPage extends StatelessWidget {
  const AboutPage({super.key, required this.onCheckUpdate});

  final Future<bool> Function() onCheckUpdate;

  @override
  Widget build(BuildContext context) => SettingsDetailScaffold(
        title: const Text('关于'),
        actions: settingsDetailActions(context),
        body: AboutContent(
          children: [
            _ProjectHeader(onCheckUpdate: onCheckUpdate),
            const SizedBox(height: 24),
            LayoutBuilder(builder: (context, constraints) {
              final sections = [
                SettingsSection(
                  margin: EdgeInsetsDirectional.zero,
                  title: const Text('项目'),
                  tiles: [
                    aboutLinkTile(
                      context,
                      icon: Icons.code_rounded,
                      title: '源代码',
                      url: ApiEndpoints.sourceUrl,
                    ),
                    aboutLinkTile(
                      context,
                      icon: Icons.language_rounded,
                      title: '项目主页',
                      url: ApiEndpoints.projectUrl,
                    ),
                    aboutLinkTile(
                      context,
                      icon: Icons.bug_report_rounded,
                      title: '问题反馈',
                      url: '${ApiEndpoints.sourceUrl}/issues',
                    ),
                    aboutLinkTile(
                      context,
                      icon: Icons.forum_rounded,
                      title: 'Telegram',
                      url: ApiEndpoints.telegramGroup,
                    ),
                  ],
                ),
                SettingsSection(
                  margin: EdgeInsetsDirectional.zero,
                  title: const Text('开源'),
                  tiles: [
                    aboutLinkTile(
                      context,
                      icon: Icons.handshake_outlined,
                      title: '贡献指南',
                      url:
                          '${ApiEndpoints.sourceUrl}/blob/main/static/doc/CONTRIBUTING.md',
                    ),
                    aboutLinkTile(
                      context,
                      icon: Icons.favorite_outline_rounded,
                      title: '致谢',
                      route: '/settings/about/credits',
                    ),
                    aboutLinkTile(
                      context,
                      icon: Icons.balance_rounded,
                      title: 'GPL-3.0 许可证',
                      url: '${ApiEndpoints.sourceUrl}/blob/main/LICENSE',
                    ),
                    aboutLinkTile(
                      context,
                      icon: Icons.description_outlined,
                      title: '第三方许可证',
                      route: '/settings/about/license',
                    ),
                  ],
                ),
              ];
              if (constraints.maxWidth >= 640 &&
                  MediaQuery.textScalerOf(context).scale(14) < 21) {
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: sections[0]),
                    const SizedBox(width: 16),
                    Expanded(child: sections[1]),
                  ],
                );
              }
              return Column(
                children: [
                  sections[0],
                  const SizedBox(height: 24),
                  sections[1],
                ],
              );
            }),
          ],
        ),
      );
}

class _ProjectHeader extends StatelessWidget {
  const _ProjectHeader({required this.onCheckUpdate});

  final Future<bool> Function() onCheckUpdate;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final embedded = SettingsPaneScope.isEmbedded(context);
    final nameStyle = embedded
        ? theme.textTheme.headlineSmall
        : theme.textTheme.displayMedium;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            header: true,
            child: Text(
              'Kazumi',
              style: nameStyle?.copyWith(
                color: colors.primary,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            ApiEndpoints.version,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 12),
          Text(
            '基于自定义规则的开源番剧应用',
            style: theme.textTheme.bodyLarge,
          ),
          const SizedBox(height: 20),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              CheckUpdateButton(onCheckUpdate: onCheckUpdate),
              TextButton(
                style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
                onPressed: () => openAboutLink(
                  context,
                  '${ApiEndpoints.sourceUrl}/releases',
                ),
                child: const Text('更新日志'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
