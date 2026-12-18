import 'package:amule_api/amule_api.dart';
import 'package:flutter/services.dart';
import 'package:logger/logger.dart';

import '../bridges/desktop_shell.g.dart';

/// The desktop's native shell, behind the generated bridge nobody else
/// imports: the macOS runner, which shows the finished-file notifications and
/// the picker of the copies' folder, and the Windows one, which for now has
/// only the picker.
///
/// Built by `bootstrap.dart` and handed to `AmuleEngine.start`, which calls it
/// only on the desktop: on Android the foreground service announces the
/// finished files.
class DesktopShellGateway {
  DesktopShellGateway({DesktopShellHostApi? hostApi, Logger? logger})
    : _hostApi = hostApi ?? DesktopShellHostApi(),
      _logger = logger ?? silentLogger();

  final DesktopShellHostApi _hostApi;
  final Logger _logger;

  /// Announces [file], finished. It does not throw: a lost notification must
  /// not stop whoever reads the downloads. The Windows runner answers
  /// `unimplemented`, and one that does not answer at all (Linux, today) gives
  /// an error too: both end up here, in the log.
  Future<void> notifyDownloadFinished(DownloadItem file) async {
    try {
      await _hostApi.notifyDownloadFinished(file.name);
    } on PlatformException catch (error) {
      _logger.d('Finished-file notification not shown', error: error);
    }
  }

  /// The system's folder picker: the chosen path, or null if the person
  /// cancels. A runner that does not answer counts as a cancel: the folder
  /// stays as it was, and there is nothing to say about a folder nobody chose.
  Future<String?> chooseFolder() async {
    try {
      return await _hostApi.chooseFolder();
    } on PlatformException catch (error) {
      _logger.w('Folder picker not opened', error: error);
      return null;
    }
  }
}
