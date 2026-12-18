/// The status of a transfer: the eleven values of `GET /api/v1/downloads`.
enum DownloadStatus {
  downloading,
  waiting,
  hashing,
  allocating,
  paused,
  stopped,
  completing,
  completed,
  erroneous,
  insufficientDisk,
  unknown,
}

/// The priority of a download. `auto` is amuled choosing it by itself.
enum DownloadPriority { low, normal, high, auto }

/// The state of a transfer in progress or completed on `amuled`.
class DownloadItem {
  const DownloadItem({
    required this.hash,
    required this.name,
    required this.sizeBytes,
    required this.completedBytes,
    required this.speedBytesPerSecond,
    required this.status,
    required this.progressPercent,
    required this.totalSources,
    required this.transferringSources,
    this.unavailableSources = 0,
    this.averageSpeedBytesPerSecond,
    this.canClearFromList = false,
    this.priority,
  });

  final String hash;
  final String name;
  final int sizeBytes;
  final int completedBytes;
  final int speedBytesPerSecond;
  final DownloadStatus status;
  final int progressPercent;
  final int totalSources;
  final int transferringSources;
  final int unavailableSources;

  /// The measured average speed; `null` until enough has been observed to
  /// derive a time from it without making it up.
  final double? averageSpeedBytesPerSecond;

  /// The engine can really remove it from the list. True only for a completed
  /// download that `/shared` would not bring back: see
  /// `mergeDownloadsWithShared`.
  final bool canClearFromList;

  /// `null` for a finished file read from `/shared`, which does not carry it.
  final DownloadPriority? priority;

  /// The same data, with what the service knows and the engine does not.
  DownloadItem withLocalKnowledge({
    double? averageSpeedBytesPerSecond,
    bool canClearFromList = false,
  }) => DownloadItem(
    hash: hash,
    name: name,
    sizeBytes: sizeBytes,
    completedBytes: completedBytes,
    speedBytesPerSecond: speedBytesPerSecond,
    status: status,
    progressPercent: progressPercent,
    totalSources: totalSources,
    transferringSources: transferringSources,
    unavailableSources: unavailableSources,
    averageSpeedBytesPerSecond: averageSpeedBytesPerSecond,
    canClearFromList: canClearFromList,
    priority: priority,
  );

  // From the status only, never from the percentage: 100% is not yet a saved
  // file, and `completing` is exactly that moment.
  bool get isCompleted => status == DownloadStatus.completed;

  bool get isPaused =>
      status == DownloadStatus.paused || status == DownloadStatus.stopped;

  /// It can be resumed: after a full disk the engine restarts with `resume`,
  /// as from a pause.
  bool get canResume => isPaused || status == DownloadStatus.insufficientDisk;

  /// It can be paused. Not while it is saving the file, nor when it is stopped
  /// by a problem: for those a pause button would not tell the truth.
  bool get canPause => switch (status) {
    DownloadStatus.downloading ||
    DownloadStatus.waiting ||
    DownloadStatus.hashing ||
    DownloadStatus.allocating => true,
    DownloadStatus.paused ||
    DownloadStatus.stopped ||
    DownloadStatus.completing ||
    DownloadStatus.completed ||
    DownloadStatus.erroneous ||
    DownloadStatus.insufficientDisk ||
    DownloadStatus.unknown => false,
  };

  /// It can be cancelled. Not when the engine would refuse with a `409`: while
  /// it verifies or saves the file (upstream docs, `DELETE /downloads/{hash}`:
  /// see docs/vendor/amule.md).
  bool get canCancel => switch (status) {
    DownloadStatus.hashing ||
    DownloadStatus.completing ||
    DownloadStatus.completed => false,
    DownloadStatus.downloading ||
    DownloadStatus.waiting ||
    DownloadStatus.allocating ||
    DownloadStatus.paused ||
    DownloadStatus.stopped ||
    DownloadStatus.erroneous ||
    DownloadStatus.insufficientDisk ||
    DownloadStatus.unknown => true,
  };
}
