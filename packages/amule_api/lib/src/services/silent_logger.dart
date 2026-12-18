import 'package:logger/logger.dart';

/// A logger that is off, the default of the services that accept one.
///
/// It exists so that there is no global logger to reach for: a service that is
/// not handed the real one does not log, instead of fetching it from outside.
/// The real one is built by the host app, with whatever filter it wants (for
/// instance one that turns it off outside debug builds).
Logger silentLogger() => Logger(level: Level.off);
