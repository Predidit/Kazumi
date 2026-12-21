import 'dart:io';

enum SuperResolutionMode {
  off(
    storageValue: 1,
    label: '关闭',
  ),
  optimize(
    storageValue: 4,
    label: '仅优化',
    description: '仅使用 Anime4K S 模型修复画面，保持原始分辨率',
  ),
  efficiency(
    storageValue: 2,
    label: '效率档',
    description: 'Anime4K S/M 模型，开销较低',
  ),
  quality(
    storageValue: 3,
    label: '质量档',
    description: 'Anime4K VL 模型，需要较强图形性能',
  );

  const SuperResolutionMode({
    required this.storageValue,
    required this.label,
    this.description,
  });

  final int storageValue;
  final String label;
  final String? description;

  static SuperResolutionMode fromStorageValue(int value) {
    return SuperResolutionMode.values.firstWhere(
      (mode) => mode.storageValue == value,
      orElse: () => SuperResolutionMode.off,
    );
  }
}

enum SuperResolutionShader {
  fragment(
    storageValue: 1,
    label: '片段着色器',
    description: 'Anime4K 原版，兼容性最好',
  ),
  compute(
    storageValue: 2,
    label: '计算着色器',
    description: '画面与原版一致，通常更快',
  );

  const SuperResolutionShader({
    required this.storageValue,
    required this.label,
    required this.description,
  });

  final int storageValue;
  final String label;
  final String description;

  /// Compute variants are offered on Windows, Linux, and Android.
  static bool get selectable =>
      Platform.isWindows || Platform.isLinux || Platform.isAndroid;

  static SuperResolutionShader fromStorageValue(int value) {
    if (!selectable) {
      return SuperResolutionShader.fragment;
    }
    return SuperResolutionShader.values.firstWhere(
      (shader) => shader.storageValue == value,
      orElse: () => SuperResolutionShader.fragment,
    );
  }
}
