import 'package:flutter/material.dart';
import 'package:kazumi/bean/dialog/dialog_helper.dart';
import 'package:kazumi/services/network/metered_network_service.dart';
import 'package:kazumi/services/storage/storage.dart';
import 'package:kazumi/services/video_source/source_probe_queue.dart';

extension ProbeModeLabel on ProbeMode {
  String get label => automatic ? '自动 $limit 路' : '手动';
}

/// A saved Wi-Fi preference never enables mobile probes, or vice versa.
class SourceProbePreferences {
  const SourceProbePreferences({required this.wifi, required this.mobile});
  final ProbeMode wifi;
  final ProbeMode mobile;

  factory SourceProbePreferences.read() => SourceProbePreferences(
    wifi: ProbeMode.stored(
      GStorage.getSetting(SettingsKeys.wifiSourceProbeMode),
    ),
    mobile: ProbeMode.stored(
      GStorage.getSetting(SettingsKeys.mobileSourceProbeMode),
      fallback: ProbeMode.manual,
    ),
  );

  ProbeMode forNetwork(NetworkTransport network) => switch (network) {
    NetworkTransport.wifi => wifi,
    NetworkTransport.mobile => mobile,
    NetworkTransport.offline || NetworkTransport.other => ProbeMode.manual,
  };

  String get summary => 'Wi-Fi · ${wifi.label}　移动数据 · ${mobile.label}';

  static Future<void> edit() async {
    await KazumiDialog.show<void>(builder: (_) => const _ProbeSettingsDialog());
  }
}

class _ProbeSettingsDialog extends StatefulWidget {
  const _ProbeSettingsDialog();

  @override
  State<_ProbeSettingsDialog> createState() => _ProbeSettingsDialogState();
}

class _ProbeSettingsDialogState extends State<_ProbeSettingsDialog> {
  final initial = SourceProbePreferences.read();
  late ProbeMode wifi = initial.wifi;
  late ProbeMode mobile = initial.mobile;
  bool saving = false;

  Future<void> _save() async {
    if (saving) return;
    setState(() => saving = true);
    try {
      if (wifi != initial.wifi) {
        await GStorage.putSetting(SettingsKeys.wifiSourceProbeMode, wifi.name);
      }
      if (mobile != initial.mobile) {
        await GStorage.putSetting(
          SettingsKeys.mobileSourceProbeMode,
          mobile.name,
        );
      }
      if (mounted) KazumiDialog.dismiss(context: context);
    } catch (_) {
      if (!mounted) return;
      setState(() => saving = false);
      KazumiDialog.showToast(context: context, message: '设置保存失败，请重试');
    }
  }

  Widget _selector(
    String title,
    IconData icon,
    ProbeMode value,
    ValueChanged<ProbeMode> select,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Icon(icon, size: 19),
            const SizedBox(width: 8),
            Text(title, style: Theme.of(context).textTheme.titleSmall),
          ],
        ),
        const SizedBox(height: 8),
        SegmentedButton<ProbeMode>(
          segments: [
            for (final mode in ProbeMode.values)
              ButtonSegment(
                value: mode,
                label: Text(mode.label, textAlign: TextAlign.center),
              ),
          ],
          style: SegmentedButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 10),
          ),
          showSelectedIcon: false,
          selected: {value},
          onSelectionChanged: saving
              ? null
              : (values) => setState(() => select(values.single)),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AlertDialog(
      title: const Text('播放来源测速'),
      scrollable: true,
      content: SizedBox(
        width: 440,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              '打开「开始观看」时，静音测试各源首条结果的第 1 集，显示首帧耗时。',
              style: theme.textTheme.bodyMedium,
            ),
            const SizedBox(height: 20),
            _selector('Wi-Fi', Icons.wifi_rounded, wifi, (mode) => wifi = mode),
            const SizedBox(height: 16),
            _selector(
              '移动数据',
              Icons.signal_cellular_alt_rounded,
              mobile,
              (mode) => mobile = mode,
            ),
            const SizedBox(height: 16),
            Text(
              '路数表示同时测速的来源数。8 路更耗流量和内存，手动模式仅在点击测速后加载视频。',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            if (mobile.automatic) ...[
              const SizedBox(height: 8),
              Text(
                '使用移动数据时也会自动加载视频，包括从 Wi-Fi 切换至移动数据时。',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.error,
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: saving
              ? null
              : () => KazumiDialog.dismiss(context: context),
          child: const Text('取消'),
        ),
        FilledButton(onPressed: saving ? null : _save, child: const Text('保存')),
      ],
    );
  }
}
