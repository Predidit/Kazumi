import 'dart:io';

import 'package:kazumi/services/platform/windows_package_identity.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:path_provider_windows/path_provider_windows.dart';
import 'package:win32/win32.dart';

/// Routes app support data through the package's physical LocalCache path,
/// since renames via the redirected AppData path fail across volumes when the
/// package is installed on a non-system drive.
void registerMsixPathProvider() {
  final packageFamilyName = currentPackageFamilyName;
  if (packageFamilyName == null) return;
  PathProviderPlatform.instance = _MsixPathProvider(packageFamilyName);
}

class _MsixPathProvider extends PathProviderWindows {
  _MsixPathProvider(this.packageFamilyName);

  final String packageFamilyName;

  @override
  Future<String?> getApplicationSupportPath() async {
    final virtualPath = await super.getApplicationSupportPath();
    final [roamingAppData, localAppData] = await Future.wait<String?>([
      getPath(FOLDERID_RoamingAppData),
      getPath(FOLDERID_LocalAppData),
    ]);
    if (virtualPath == null ||
        roamingAppData == null ||
        localAppData == null ||
        !p.isWithin(roamingAppData, virtualPath)) {
      return virtualPath;
    }
    final physicalPath = p.join(
      localAppData,
      'Packages',
      packageFamilyName,
      'LocalCache',
      'Roaming',
      p.relative(virtualPath, from: roamingAppData),
    );
    // Folders that already existed in the real AppData are not redirected.
    return Directory(physicalPath).existsSync() ? physicalPath : virtualPath;
  }
}
