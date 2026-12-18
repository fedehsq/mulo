import 'package:amule_lan/models.dart';
import 'package:meta/meta.dart';

/// How far reading the pairings from the keychain has got.
enum PairedPhonesStatus { loading, ready, failed }

/// The paired phones, as «Sul telefono» shows them.
@immutable
class PairedPhones {
  const PairedPhones({required this.status, this.phones = const []});

  final PairedPhonesStatus status;
  final List<PairedPhone> phones;
}

/// A phone's file list, or why there is none.
sealed class PhoneFilesResult {
  const PhoneFilesResult();
}

final class PhoneFilesLoaded extends PhoneFilesResult {
  const PhoneFilesLoaded(this.files);

  final List<PhoneFile> files;
}

final class PhoneFilesNotFound extends PhoneFilesResult {
  const PhoneFilesNotFound();
}

final class PhoneFilesRevoked extends PhoneFilesResult {
  const PhoneFilesRevoked();
}
