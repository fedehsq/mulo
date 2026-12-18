/// Test helpers for the apps: the test phones, a fake phone on the loopback,
/// the fake service and listener.
///
/// This package's suite and the apps' use them, instead of two copies that
/// drift. No production code imports this library.
library;

export 'testing/phones.dart';
