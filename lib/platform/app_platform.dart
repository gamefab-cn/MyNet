import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Platform helpers and data-directory resolution across desktop and mobile.
class AppPlatform {
  const AppPlatform._();

  static bool get isWindows => Platform.isWindows;
  static bool get isAndroid => Platform.isAndroid;
  static bool get isIOS => Platform.isIOS;
  static bool get isMobile => Platform.isAndroid || Platform.isIOS;
  static bool get isDesktop =>
      Platform.isWindows || Platform.isLinux || Platform.isMacOS;

  static Future<Directory> resolveDefaultDataDir({
    required String exeDirPath,
    String? override,
  }) async {
    final envOverride = Platform.environment['MYNET_DATA_DIR'];
    if (envOverride != null && envOverride.trim().isNotEmpty) {
      return Directory(p.normalize(p.absolute(envOverride.trim())));
    }
    if (override != null && override.trim().isNotEmpty) {
      return Directory(p.normalize(p.absolute(override.trim())));
    }
    if (Platform.isAndroid || Platform.isIOS) {
      final support = await getApplicationSupportDirectory();
      return Directory(p.normalize(p.join(support.path, 'userdata')));
    }
    // Flutter's Windows runner already uses <exe>/data for its own assets,
    // so the portable desktop data directory is named userdata instead.
    return Directory(p.normalize(p.absolute(p.join(exeDirPath, 'userdata'))));
  }
}
