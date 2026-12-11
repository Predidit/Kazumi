import 'package:flutter_test/flutter_test.dart';
import 'package:kazumi/services/update/auto_updater.dart';

void main() {
  final assets = [
    {'name': 'Kazumi_windows_2.4.9.msix'},
    {'name': 'Kazumi_windows_2.4.9.zip'},
  ];

  test('portable installations prefer the ZIP asset', () {
    final types = windowsUpdateTypes(null);
    expect(types, [InstallationType.windowsPortable, InstallationType.windowsMsix]);
    expect(getUpdateAssetForType(assets, types.first), assets[1]);
  });

  test('packaged installations prefer the MSIX asset', () {
    final types = windowsUpdateTypes('test_family');
    expect(types, [InstallationType.windowsMsix, InstallationType.windowsPortable]);
    expect(getUpdateAssetForType(assets, types.first), assets[0]);
  });
}
