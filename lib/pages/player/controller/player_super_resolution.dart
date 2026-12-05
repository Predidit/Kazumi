import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform;
import 'package:kazumi/utils/constants.dart';

enum SuperResolutionMode {
  off(
    storageValue: 1,
    label: '关闭',
    description: '默认禁用超分辨率',
  ),
  efficiency(
    storageValue: 2,
    label: '效率档',
    description: '默认启用基于Anime4K的超分辨率 (效率优先)',
  ),
  quality(
    storageValue: 3,
    label: '质量档',
    description: '默认启用基于Anime4K的超分辨率 (质量优先)',
  );

  const SuperResolutionMode({
    required this.storageValue,
    required this.label,
    required this.description,
  });

  final int storageValue;
  final String label;
  final String description;

  static SuperResolutionMode fromStorageValue(int value) {
    return SuperResolutionMode.values.firstWhere(
      (mode) => mode.storageValue == value,
      orElse: () => SuperResolutionMode.off,
    );
  }

  /// On Android, returns no shaders until the VO reports its GPU context.
  List<String> resolveShaders({required String? gpuContext}) {
    final bool useCompute;
    switch (defaultTargetPlatform) {
      case TargetPlatform.macOS || TargetPlatform.iOS:
        useCompute = false;
      case TargetPlatform.android:
        if (gpuContext == null) return const <String>[];
        useCompute = gpuContext == 'androidvk';
      default:
        useCompute = true;
    }
    return switch (this) {
      SuperResolutionMode.efficiency =>
        useCompute ? mpvAnime4KShadersLiteCompute : mpvAnime4KShadersLite,
      SuperResolutionMode.quality =>
        useCompute ? mpvAnime4KShadersCompute : mpvAnime4KShaders,
      SuperResolutionMode.off => const <String>[],
    };
  }
}
