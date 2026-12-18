import 'package:logger/logger.dart';

/// A logger that is off, the default of the services that accept one: whoever
/// is not given the real one does not log, instead of reaching for it.
///
/// The same as `silentLogger()` in `amule_api`, written here so as not to
/// depend on the engine client for one line: the TV does not have it.
Logger silentLogger() => Logger(level: Level.off);
