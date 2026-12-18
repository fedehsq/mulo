// pigeon's input: the contract between the app and its desktop runners
// (macOS, Windows).
// Regenerate from `apps/mulo/` with
// `fvm dart run pigeon --input pigeons/desktop_shell.dart`.
// Outside lib/: it is not app code, and nothing must import it.
import 'package:pigeon/pigeon.dart';

@ConfigurePigeon(
  PigeonOptions(
    dartOut: 'lib/bridges/desktop_shell.g.dart',
    dartPackageName: 'mule',
    swiftOut: 'macos/Runner/DesktopShell.g.swift',
    cppHeaderOut: 'windows/runner/desktop_shell.g.h',
    cppSourceOut: 'windows/runner/desktop_shell.g.cpp',
    cppOptions: CppOptions(namespace: 'desktop_shell'),
  ),
)
/// What the app asks of the desktop's native shell: the macOS runner
/// implements all of it, the Windows one only [chooseFolder].
@HostApi()
abstract class DesktopShellHostApi {
  /// Announces a finished file with a system notification. The text is
  /// written by the runner, with its translations: only the name passes here.
  void notifyDownloadFinished(String fileName);

  /// Opens the system folder picker (folders only, with «New Folder»): the
  /// chosen path, or null if the person cancels. It becomes the folder of the
  /// finished files' copies; whether it can be used is the plugin's call, not
  /// the runner's.
  @async
  String? chooseFolder();
}
