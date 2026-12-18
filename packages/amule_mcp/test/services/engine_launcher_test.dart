import 'dart:io';

import 'package:amule_mcp/src/powershell.dart';
import 'package:amule_mcp/src/services/engine_launcher.dart';
import 'package:test/test.dart';

void main() {
  group('opening the app', () {
    test('behind the other windows, never hidden', () {
      expect(macosOpenArguments(appPath: '/Applications/X.app'), [
        '-g',
        '/Applications/X.app',
      ]);
      expect(macosOpenArguments(bundleId: 'org.example.x'), [
        '-g',
        '-b',
        'org.example.x',
      ]);
      // `-j` left the engine stopped until the person clicked the Dock
      // (2026-11-15).
      expect(macosOpenArguments(appPath: '/x.app'), isNot(contains('-j')));
    });

    test('calls /usr/bin/open, and a non-zero exit is an error', () async {
      final calls = <List<String>>[];
      var exitCode = 0;
      final launcher = MacosEngineLauncher(
        bundleId: 'org.example.x',
        runner: (executable, arguments, {required timeout}) async {
          calls.add([executable, ...arguments]);
          // A hung command is killed: no opening without a limit.
          expect(timeout, launcherTimeout);
          return (exitCode: exitCode, stdout: '');
        },
      );

      await launcher.launch();
      expect(calls.single, ['/usr/bin/open', '-g', '-b', 'org.example.x']);

      exitCode = 1;
      await expectLater(launcher.launch(), throwsA(isA<ProcessException>()));
    });
  });

  group('opening the app on Windows', () {
    test('minimized and not activated by the opener, from its folder', () {
      expect(windowsStartScript(r"C:\Program Files\L'app\x.exe").split('; '), [
        r"$ErrorActionPreference = 'Stop'",
        r'$shell = New-Object -ComObject WScript.Shell',
        r"$shell.CurrentDirectory = 'C:\Program Files\L''app'",
        // 7 is SW_SHOWMINNOACTIVE: minimized and, as far as the opener
        // goes, not active. PowerShell adds the double quotes, not the
        // command line.
        r"[void]$shell.Run([char]34 + 'C:\Program Files\L''app\x.exe' + "
            r'[char]34, 7, $false)',
      ]);
      expect(
        windowsStartScript(r"C:\Program Files\L'app\x.exe"),
        isNot(contains('"')),
      );
      expect(() => windowsStartScript('x.exe'), throwsArgumentError);
    });

    test('at the root of a drive the folder is the root, not "C:"', () {
      expect(
        windowsStartScript(r'D:\x.exe'),
        contains(r"$shell.CurrentDirectory = 'D:\'"),
      );
    });

    test('calls PowerShell, and a non-zero exit is an error', () async {
      final calls = <List<String>>[];
      var exitCode = 0;
      final launcher = WindowsEngineLauncher(
        exePath: r'C:\Apps\x.exe',
        powershell:
            r'C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe',
        runner: (executable, arguments, {required timeout}) async {
          calls.add([executable, ...arguments]);
          expect(timeout, launcherTimeout);
          return (exitCode: exitCode, stdout: '');
        },
      );

      await launcher.launch();
      expect(calls.single, [
        r'C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe',
        ...powershellArguments(windowsStartScript(r'C:\Apps\x.exe')),
      ]);

      exitCode = 1;
      await expectLater(launcher.launch(), throwsA(isA<ProcessException>()));
    });
  });
}
