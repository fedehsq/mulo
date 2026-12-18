import 'dart:io';

import '../powershell.dart';
import '../repositories/macos_keychain_password_repository.dart';

/// `open` and PowerShell return as soon as the app is requested from the
/// system: half a minute is already a hung command, which is killed.
const Duration launcherTimeout = Duration(seconds: 30);

/// Whoever opens the app that starts the engine, when the engine does not
/// answer.
abstract interface class EngineLauncher {
  Future<void> launch();

  /// Kills an opening still in progress: the server is exiting.
  void dispose();
}

/// The `/usr/bin/open` arguments to open the app, by path or by bundle id.
/// They live here, in one place, because one day the app may have its own
/// way to start in the background, and it will be added here.
///
/// `-g` opens the app without bringing it to the front: the window appears
/// behind the others, and the focus stays where it was. No `-j` (hidden):
/// tried on 2026-11-15, with the window hidden the engine does not start
/// until the person clicks the Dock icon (the cause is still to be found).
List<String> macosOpenArguments({String? appPath, String? bundleId}) {
  if (appPath != null) return ['-g', appPath];
  if (bundleId != null) return ['-g', '-b', bundleId];
  throw ArgumentError('appPath or bundleId');
}

/// Opens the app with `/usr/bin/open`, which returns as soon as it has asked
/// the system.
class MacosEngineLauncher implements EngineLauncher {
  /// Without [runner], the real commands ([SystemCommands]).
  MacosEngineLauncher({this.appPath, this.bundleId, CommandRunner? runner})
    : _commands = runner == null ? SystemCommands() : null,
      _injectedRunner = runner;

  final String? appPath;
  final String? bundleId;
  final SystemCommands? _commands;
  final CommandRunner? _injectedRunner;

  @override
  Future<void> launch() async {
    final result = await (_injectedRunner ?? _commands!.run)(
      '/usr/bin/open',
      macosOpenArguments(appPath: appPath, bundleId: bundleId),
      timeout: launcherTimeout,
    );
    if (result.exitCode != 0) {
      throw ProcessException(
        '/usr/bin/open',
        const [],
        'open exited with ${result.exitCode}',
        result.exitCode,
      );
    }
  }

  @override
  void dispose() => _commands?.killRunning();
}

/// The PowerShell script that starts the app's executable minimized, without
/// taking the focus.
///
/// `WScript.Shell.Run` with style 7 (`SW_SHOWMINNOACTIVE`) and no wait
/// returns as soon as the process is created, like `open`. The style travels
/// in `STARTUPINFO`, and the runner's first `ShowWindow` uses it instead of
/// its `SW_SHOWNORMAL`: the window starts minimized on the taskbar (tried on
/// 2026-11-15). Not `Start-Process -WindowStyle Minimized`, which is
/// `SW_SHOWMINIMIZED`: minimized, but active. It still takes the focus,
/// with either (same test): probably because Flutter's runner calls
/// `SetFocus` on the content when it creates the window, and that activates
/// it. It is the runner's code, not the opener's.
///
/// The working directory is the executable's, as when it is opened from File
/// Explorer; at the root of a drive it is `C:\`, not `C:` (which means "the
/// current directory of C:").
String windowsStartScript(String exePath) {
  final separator = exePath.lastIndexOf(RegExp(r'[\\/]'));
  if (separator <= 0) throw ArgumentError.value(exePath, 'exePath');
  final folder = exePath.substring(0, separator);
  final directory = folder.endsWith(':') ? '$folder\\' : folder;
  // `Run` wants a command line: the path in double quotes, which a Windows
  // path cannot contain. PowerShell adds the quotes (`[char]34`): no `"`
  // reaches powershell.exe's command line, where its quoting rules would
  // read it.
  return [
    r"$ErrorActionPreference = 'Stop'",
    r'$shell = New-Object -ComObject WScript.Shell',
    '\$shell.CurrentDirectory = ${powershellLiteral(directory)}',
    '[void]\$shell.Run([char]34 + ${powershellLiteral(exePath)} + [char]34, '
        '7, \$false)',
  ].join('; ');
}

/// Starts the app with PowerShell ([windowsStartScript]).
class WindowsEngineLauncher implements EngineLauncher {
  /// Without [runner], the real commands ([SystemCommands]).
  WindowsEngineLauncher({
    required this.exePath,
    required this.powershell,
    CommandRunner? runner,
  }) : _commands = runner == null ? SystemCommands() : null,
       _injectedRunner = runner;

  final String exePath;

  /// The absolute `powershell.exe` ([powershellPath]).
  final String powershell;
  final SystemCommands? _commands;
  final CommandRunner? _injectedRunner;

  @override
  Future<void> launch() async {
    final result = await (_injectedRunner ?? _commands!.run)(
      powershell,
      powershellArguments(windowsStartScript(exePath)),
      timeout: launcherTimeout,
    );
    if (result.exitCode != 0) {
      throw ProcessException(
        powershell,
        const [],
        'WScript.Shell.Run failed: PowerShell exited with ${result.exitCode}',
        result.exitCode,
      );
    }
  }

  @override
  void dispose() => _commands?.killRunning();
}
