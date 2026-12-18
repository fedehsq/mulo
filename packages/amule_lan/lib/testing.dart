/// Test helpers: the reader of the shared protocol fixtures.
///
/// The fixtures are the contract between this package and the phone's Kotlin
/// server (protocol, §12), whose JUnit suite reads the same files. This
/// reader serves this package's own suite: it finds them by a path relative
/// to the package's folder. No production code imports this library.
library;

export 'src/testing/protocol_fixtures.dart';
