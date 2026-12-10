import 'package:flutter_test/flutter_test.dart';
import 'package:kazumi/services/update/auto_updater.dart';

void main() {
  final assets = [
    {'name': 'Kazumi_windows_2.4.9.msix'},
    {'name': 'Kazumi_windows_2.4.9.zip'},
  ];

  for (final (family, preferred, alternate, extension) in [
    (
      null,
      InstallationType.windowsPortable,
      InstallationType.windowsMsix,
      'zip',
    ),
    (
      'test_family',
      InstallationType.windowsMsix,
      InstallationType.windowsPortable,
      'msix',
    ),
  ]) {
    test('recommends the matching Windows $extension update', () {
      final types = windowsUpdateTypes(family);
      final info = UpdateInfo(
        version: '2.4.9',
        description: '',
        downloadUrl: '',
        releaseNotes: '',
        publishedAt: '',
        availableInstallationTypes: types,
      );
      expect(types, [preferred, alternate]);
      final asset =
          getUpdateAssetForType(assets, info.recommendedInstallationType);
      expect(asset?['name'], endsWith('.$extension'));
    });
  }
}
