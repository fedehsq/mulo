// The Xcode build phase of a macOS app that uses the plugin:
//
//   cd "$FLUTTER_APPLICATION_PATH" && "$FLUTTER_ROOT/bin/dart" run amule_engine:bundle_macos
//
// Finds the plugin's folder from the app's package_config — in the pub cache
// if it comes from git, in the checkout if by path — and runs
// `tool/engine_binaries.sh bundle-macos` there, which copies the engine into
// the bundle. Without it, whoever takes the plugin from git would have to
// write the pub cache path by hand in the build phase, and change it at every
// commit.
import 'dart:io';
import 'dart:isolate';

Future<void> main() async {
  final library = await Isolate.resolvePackageUri(
    Uri.parse('package:amule_engine/amule_engine.dart'),
  );
  // With `dart run amule_engine:bundle_macos` this does not happen: pub would
  // not run it without the package among the dependencies. It happens when the
  // file is run by path (`dart <pub cache>/amule_engine-x.y.z/bin/bundle_macos.dart`):
  // the package config is looked for next to the script, and in the pub cache
  // there is none.
  if (library == null) {
    stderr.writeln(
      'error: amule_engine is not in the package config: run it from the '
      'app\'s folder with `dart run amule_engine:bundle_macos`',
    );
    exitCode = 1;
    return;
  }
  final script = library.resolve('../tool/engine_binaries.sh').toFilePath();
  // `bash` explicitly and not the script alone: the execute bit is not
  // guaranteed in every copy of the plugin (an archive, a file system that
  // drops it).
  final Process process;
  try {
    process = await Process.start('bash', [
      script,
      'bundle-macos',
    ], mode: ProcessStartMode.inheritStdio);
  } on ProcessException catch (error) {
    // Without `bash` on the build phase's PATH: a message in Xcode's log
    // instead of a stack trace, and the build stops.
    stderr.writeln('error: cannot start bash: ${error.message}');
    exitCode = 1;
    return;
  }
  exitCode = await process.exitCode;
}
