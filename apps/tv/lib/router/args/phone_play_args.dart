import 'package:go_router/go_router.dart';

/// The parameters of `Routes.phonePlay`: two segments, both required.
class PhonePlayArgs {
  const PhonePlayArgs({required this.pin, required this.fileId});

  /// From the route's path: go_router does not match it without the two
  /// segments, and the `!` cannot fire.
  factory PhonePlayArgs.of(GoRouterState state) => PhonePlayArgs(
    pin: state.pathParameters['pin']!,
    fileId: state.pathParameters['fileId']!,
  );

  /// The fingerprint of the phone's certificate.
  final String pin;

  /// The file's opaque id, as the phone lists it.
  final String fileId;
}
