// The CMake install step of a Windows app that uses the plugin (the block to
// paste into `windows/CMakeLists.txt` is in the README):
//
//   dart run amule_engine:bundle_windows <executable folder>
//
// Like `bundle_macos.dart`: finds the plugin's folder from the app's
// package_config and runs `tool/engine_binaries.sh bundle-windows` there,
// which downloads the engine into the per-user cache and copies it into
// `<folder>\bin`.
//
// With Git for Windows' bash, and not with a Dart copy of the script: the
// download, the hash check and the cache stay in one place for every desktop,
// and Git for Windows is already there wherever Flutter is, which needs it.
// The bash is found from `git`, never from the PATH: the first `bash.exe` on
// the PATH is often WSL's (`C:\Windows\System32\bash.exe`), which would run
// the script in Linux, with other paths and another cache.
import 'dart:io';
import 'dart:isolate';

Future<void> main(List<String> arguments) async {
  if (arguments.length != 1) {
    stderr.writeln(
      'usage: dart run amule_engine:bundle_windows <executable folder>',
    );
    exitCode = 2;
    return;
  }
  final library = await Isolate.resolvePackageUri(
    Uri.parse('package:amule_engine/amule_engine.dart'),
  );
  // See `bundle_macos.dart`: it only happens when the file is run by path.
  if (library == null) {
    stderr.writeln(
      'error: amule_engine is not in the package config: run it from the '
      'app\'s folder with `dart run amule_engine:bundle_windows`',
    );
    exitCode = 1;
    return;
  }
  final script = library.resolve('../tool/engine_binaries.sh').toFilePath();
  final bash = await _gitBash();
  if (bash == null) {
    stderr.writeln(
      'error: cannot find Git for Windows\' bash (`git --exec-path` '
      'does not answer, or there is no bin\\bash.exe next to git)',
    );
    exitCode = 1;
    return;
  }
  final process = await Process.start(bash, [
    script,
    'bundle-windows',
    arguments.single,
  ], mode: ProcessStartMode.inheritStdio);
  exitCode = await process.exitCode;
}

// `git --exec-path` prints `<Git>/<mingw64|ucrt64>/libexec/git-core`: three
// folders up is the root of Git for Windows, with `bin\bash.exe`, which sets
// up the PATH with curl, unzip and sha256sum by itself.
Future<String?> _gitBash() async {
  try {
    final result = await Process.run('git', ['--exec-path']);
    if (result.exitCode != 0) return null;
    final root = Directory(
      (result.stdout as String).trim(),
    ).parent.parent.parent.path;
    final bash = File('$root\\bin\\bash.exe');
    return bash.existsSync() ? bash.path : null;
  } on ProcessException {
    return null;
  }
}
