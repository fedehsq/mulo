/// What checking the copy found, before deleting an original.
///
/// It lives in the package because it is the answer `EngineSyncService` waits
/// for before deleting: whoever copies the files (the host app's gateway)
/// gives it, and the rest of the copying — phases, opening — stays there.
///
/// `copyMissing` is a vanished copy that the copier is making again (Android);
/// `noCopy` is no copy, and nobody will make it again (the desktop, where
/// whoever deletes it from their folder does so on purpose): deleting the
/// original means deleting the file, and it is done only if the person agreed.
enum ExportCheckStatus {
  confirmed,
  copyMissing,
  contentDiffers,
  unverifiable,
  noCopy,
}

class ExportCheck {
  const ExportCheck(this.status, {this.directory});

  final ExportCheckStatus status;

  /// The original's folder, only with [ExportCheckStatus.confirmed] and
  /// [ExportCheckStatus.noCopy].
  final String? directory;
}
