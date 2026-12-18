/// Where the copies of finished files go.
enum SaveFolderKind {
  /// No choice: the copies folder under `Download`.
  downloads,

  /// The folder the person chose, reachable.
  chosen,

  /// Chosen but not reachable (permission lost, folder gone): meanwhile the
  /// copies go to the copies folder under `Download`.
  unavailable,

  /// Desktop: the copies folder under Downloads could not be created (on
  /// macOS the person can deny access), and no copies are made: the finished
  /// files stay in [SaveFolder.path], the engine's `Incoming`.
  fallback,

  /// iOS: the app's own `Documents/`, which the Files app shows under the
  /// app's name. Fixed: there is nothing to choose, and the copies are opened
  /// where they are (`FileExports.inPlace`).
  appDocuments,
}

class SaveFolder {
  const SaveFolder({
    required this.kind,
    this.name,
    this.path,
    this.canChoose = true,
    this.copiesHalted = false,
    this.onIpad = false,
  });

  /// Where nobody copies anything and there is nothing to choose: copies off,
  /// or the desktop until the engine has settled its folders.
  const SaveFolder.fixed()
    : this(kind: SaveFolderKind.downloads, canChoose: false);

  final SaveFolderKind kind;

  /// The readable name of the chosen folder, even when it is not reachable;
  /// `null` without a choice.
  final String? name;

  /// The real, full folder where the finished files go (the copies, or in the
  /// fallback the engine's `Incoming`): only on the desktop, where it is shown
  /// as it is. `null` on Android, where the folder is not a path the person
  /// would recognise.
  final String? path;

  final bool canChoose;

  /// Desktop: the ledger of the copies already made exists but cannot be
  /// read, and the copies are halted — making them all again would duplicate
  /// every file. The finished files stay in the engine's `Incoming`.
  final bool copiesHalted;

  /// [SaveFolderKind.appDocuments] on an iPad: Files names the place «On My
  /// iPad», not «On My iPhone». A fact the native side reports, so the UI
  /// asks no platform question.
  final bool onIpad;

  /// There is a choice to forget: going back to the default folder has
  /// something to do. The desktop fallback ([SaveFolderKind.fallback]) has
  /// one only if it has the chosen folder's name ([name]); without it, going
  /// back to the usual folder would change nothing, and the tap did nothing.
  bool get canReset =>
      canChoose &&
      (kind == SaveFolderKind.chosen ||
          kind == SaveFolderKind.unavailable ||
          name != null);
}
