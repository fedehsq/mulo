/// The file about to be deleted, as the engine describes it right now:
/// `DELETE /shared/{hash}` wants the four fields back, and refuses if anything
/// changed (docs/vendor/amule.md).
class SharedFileTarget {
  const SharedFileTarget({
    required this.ecid,
    required this.name,
    required this.directory,
    required this.incomplete,
  });

  final int ecid;
  final String name;
  final String directory;
  final bool incomplete;
}
