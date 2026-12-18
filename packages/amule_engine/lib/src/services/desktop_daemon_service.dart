import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:amule_api/amule_api.dart';
import 'package:logger/logger.dart';

import '../config/amule_engine_config.dart';
import '../models/engine_lifecycle.dart';
import '../models/save_folder.dart';
import '../repositories/engine_secret_repository.dart';
import 'desktop_engine_watchdog.dart';
import 'desktop_exports.dart';

/// Below these sizes a bootstrap file cannot be valid: the same thresholds as
/// [looksLikeServerMet] and [looksLikeNodesDat], and as Android's.
const int serverMetMinBytes = 32;
const int nodesDatMinBytes = 64;

/// How often to retry when they are missing: without a network every start
/// redid three failed downloads, some twenty seconds before the daemon.
const Duration bootstrapRetryInterval = Duration(minutes: 30);

/// A bootstrap file is downloaded only if it is missing or too small to be
/// valid. amuled rewrites them on exit with the routing table and the servers
/// it learned: downloading them again on a schedule (every 6 hours, before)
/// threw away exactly what makes it restart quickly. Like
/// `needsBootstrapDownload` on Android.
bool needsBootstrapDownload({
  required bool exists,
  required int length,
  required int minBytes,
}) => !exists || length <= minBytes;

/// Whether this start tries to download the missing bootstrap files.
///
/// [lastAttempt] is the last attempt, successful or not: counting only the
/// successes made an offline machine retry at every start. A [lastAttempt] in
/// the future (a clock moved back) blocks nothing.
bool bootstrapDownloadDue({
  required DateTime now,
  required DateTime? lastAttempt,
}) =>
    lastAttempt == null ||
    now.isBefore(lastAttempt) ||
    now.difference(lastAttempt) >= bootstrapRetryInterval;

/// A check of **shape**, not of authenticity: a plausible header and server
/// count, so that an error page or a truncated file is not written over a good
/// `server.met`. Only the TLS of the `https` address guarantees the content
/// comes from whom it claims.
bool looksLikeServerMet(Uint8List bytes) {
  if (bytes.length < 32) return false;
  final header = bytes[0];
  if (header != 0x0E && header != 0xE0) return false;
  final count = ByteData.sublistView(bytes, 1, 5).getInt32(0, Endian.little);
  return count >= 1 && count <= 1000;
}

/// Like [looksLikeServerMet], for `nodes.dat`: the versioned format (1-3) or
/// the old one with only the contact count.
bool looksLikeNodesDat(Uint8List bytes) {
  if (bytes.length < 64) return false;
  final data = ByteData.sublistView(bytes, 0, 12);
  final legacyCount = data.getInt32(0, Endian.little);
  final version = data.getInt32(4, Endian.little);
  final contactCount = data.getInt32(8, Endian.little);
  return (legacyCount == 0 &&
          version >= 1 &&
          version <= 3 &&
          contactCount >= 1 &&
          contactCount <= 10000) ||
      (legacyCount >= 1 && legacyCount <= 10000);
}

/// The folders to look for `amuled` and `amuleapi` in, in order.
///
/// Only next to the app's executable, that is in the bundle, where the
/// runner's packaging step copies them (on macOS into `Contents/Resources/bin`).
/// No project `bin/` in development: the binaries live in the plugin, and the
/// plugin does not know where the app keeps its checkout.
/// Never the `PATH` nor the current folder: those binaries are handed the
/// `amuleapi` password and the configuration folder, and an `amuled` put
/// earlier in the `PATH` by another program, or left in the folder someone
/// launched the app from, would receive it instead of ours.
///
/// Coupled with [desktopEngineUnquarantineCommand], which recognises only
/// `Contents/Resources/bin`: moving the macOS binaries elsewhere (Apple wants
/// helpers under `Contents/MacOS`, `Helpers` or `Frameworks`) must move its
/// target with them, or a quarantined `amuled` is killed at `exec` again.
List<String> desktopBinaryDirs({
  required String executablePath,
  required String separator,
}) {
  final executableDir = _parentOf(executablePath, separator);
  return [
    executableDir,
    '$executableDir${separator}bin',
    // macOS: Contents/MacOS/<app> -> Contents/Resources/bin.
    '${_parentOf(executableDir, separator)}${separator}Resources${separator}bin',
  ];
}

String _parentOf(String path, String separator) {
  final index = path.lastIndexOf(separator);
  if (index <= 0) return index == 0 ? separator : path;
  return path.substring(0, index);
}

/// The free-space threshold below which amuled stops the downloads, in MiB:
/// `GetMinFreeDiskSpace()` multiplies by 1048576 (aMule's src/Preferences.h).
/// Android's value, matching the interface's 5 GB default.
const int minFreeDiskSpaceMib = 5120;

/// The aMule version of the binaries the plugin uses, written into the first
/// `amule.conf` and into the downloads' User-Agent. It must equal `version`
/// in `amule_release.properties`, the binaries' one source: a guard test
/// compares them, because changing release and leaving the old one here
/// would raise no error.
const String amuleVersion = '3.2.0';

/// A path as an `amule.conf` value. amuled reads it with `wxFileConfig`,
/// which treats `\` in a value as an escape character: a Windows path
/// written as it is lost its backslashes and the letter after them, and
/// `C:\Users\...\Incoming` became `C:sers...ncoming` (tried on 2026-11-15:
/// «Could not create the incoming directory», and amuleapi never started).
/// Doubled, amuled reads the right path. On other systems a path usually has
/// none.
String amuleConfPath(String path) => path.replaceAll(r'\', r'\\');

/// The reverse of [amuleConfPath], for a path read from `amule.conf`.
String _fromAmuleConfPath(String value) => value.replaceAll(r'\\', r'\');

/// The first `amule.conf` of a desktop install.
///
/// ICH and obfuscation under the names the binary reads: it does not read
/// `ICHEnabled` nor the `IsClient*`/`IsServer*` keys under `[eMule]`
/// (docs/vendor/amule.md).
String initialDesktopAmuleConf({
  required String tempDirPath,
  required String incomingDirPath,
  required String amuleapiPath,
  required String apiHost,
  required int apiPort,
  required int ecPort,
  required int tcpPort,
  required int udpPort,
  required String ecPasswordDigest,
}) =>
    '[eMule]\n'
    'AppVersion=$amuleVersion\n'
    'Nick=http://www.amule.org\n'
    'Port=$tcpPort\n'
    'UDPPort=$udpPort\n'
    'UDPEnable=1\n'
    'Autoconnect=1\n'
    'ConnectToED2K=1\n'
    'ConnectToKad=1\n'
    'TempDir=${amuleConfPath(tempDirPath)}\n'
    'IncomingDir=${amuleConfPath(incomingDirPath)}\n'
    'ICH=1\n'
    'AICHTrust=0\n'
    // The first and last part of every file before the others (`PreviewPrio`
    // in `Preferences.cpp`, `files.prioritize_first_last_chunks` for
    // amuleapi): the preview starts from there. In the template, like the
    // Android copy (`initialAmuleConf`), and not with a PATCH at every start,
    // which would turn it back on for whoever had turned it off.
    'PreviewPrio=1\n'
    'CheckDiskspace=1\n'
    'MinFreeDiskSpace=$minFreeDiskSpaceMib\n'
    // On, unlike Android: the desktop has no port mapper of ours, and without
    // amuled's UPnP nobody would open the ports.
    'UPnPEnabled=1\n'
    'GeoIPEnabled=0\n'
    'GeoIPAutoUpdate=0\n\n'
    '[Obfuscation]\n'
    'IsClientCryptLayerSupported=1\n'
    'IsCryptLayerRequested=1\n'
    'IsClientCryptLayerRequired=0\n\n'
    '[ExternalConnect]\n'
    'AcceptExternalConnections=1\n'
    'ECAddress=${AmuleEndpoints.loopbackHost}\n'
    'ECPort=$ecPort\n'
    'ECPassword=$ecPasswordDigest\n\n'
    '[AmuleApi]\n'
    'Enabled=1\n'
    'BindAddress=$apiHost\n'
    'HttpPort=$apiPort\n'
    'Path=${amuleConfPath(amuleapiPath)}\n';

/// Puts this install's digest and the loopback address back into an existing
/// `amule.conf`. The secrets can change under a file already written (a reset
/// keychain, another build on the same folder): without rewriting it the old
/// digest would stay.
///
/// Only under `[ExternalConnect]`, with the rules of [withAmuleapiPath]:
/// before, the missing line was inserted after a literal
/// `'[ExternalConnect]\n'`, which a CRLF file does not have, and amuled
/// started with no EC password.
String withEcCredentials(String confText, String ecPasswordDigest) {
  final updated = _withKeyInSection(
    confText,
    '[ExternalConnect]',
    'ECAddress',
    AmuleEndpoints.loopbackHost,
  );
  return _withKeyInSection(
    updated,
    '[ExternalConnect]',
    'ECPassword',
    ecPasswordDigest,
  );
}

/// Puts the `amuleapi` path back into an existing `amule.conf`, the only line
/// that depends on where the bundle is. amuled starts `amuleapi` from
/// `[AmuleApi] Path=`: written only when the file was created, once the app's
/// bundle had been moved or rebuilt elsewhere the old path stayed, and amuled
/// started an old `amuleapi`, or none. Android rewrites it at every start for
/// the same reason (`nativeLibraryDir` changes).
///
/// Only under `[AmuleApi]`: a `Path=` in another section is not its own.
/// Without the line it adds it at the top of the section; without the section
/// it touches nothing.
String withAmuleapiPath(String confText, String amuleapiPath) =>
    _withKeyInSection(
      confText,
      '[AmuleApi]',
      'Path',
      amuleConfPath(amuleapiPath),
    );

/// Puts `amuleapi`'s address (`[AmuleApi] BindAddress=`) back on the loopback
/// in an existing `amule.conf`, at every start, like `ECAddress` in
/// [withEcCredentials] and like Android (`withApiBindAddress`): written only
/// into the first file, a conf changed later could expose the API beyond the
/// loopback, where the password is its only defence. Same rules as
/// [withAmuleapiPath].
String withApiBindAddress(String confText) => _withKeyInSection(
  confText,
  '[AmuleApi]',
  'BindAddress',
  AmuleEndpoints.loopbackHost,
);

/// Puts the finished files' folder (`[eMule] IncomingDir=`) back into an
/// existing `amule.conf`, at every start: it is `Incoming` in the data folder
/// ([desktopIncomingDirPath]), and a file written before — when amuled wrote
/// into `~/Downloads/<folder>`, and shared everything the person put there —
/// or rewritten by amuled on exit, would keep the old one. Same rules as
/// [withAmuleapiPath]: only under `[eMule]`.
String withIncomingDir(String confText, String incomingDirPath) =>
    _withKeyInSection(
      confText,
      '[eMule]',
      'IncomingDir',
      amuleConfPath(incomingDirPath),
    );

/// Puts the ports of the app's configuration back into an existing
/// `amule.conf`, at every start: written only when the file was created, a
/// port changed in `AmuleEngineConfig` never reached an install already
/// started, and the app called `amuleapi` on a port where it was not. Each one
/// only in its own section, with the rules of [withAmuleapiPath]: `[eMule]`
/// `Port=` and `UDPPort=`, `[ExternalConnect] ECPort=`, `[AmuleApi] HttpPort=`.
String withPorts(
  String confText, {
  required int tcpPort,
  required int udpPort,
  required int ecPort,
  required int apiPort,
}) {
  var updated = _withKeyInSection(confText, '[eMule]', 'Port', '$tcpPort');
  updated = _withKeyInSection(updated, '[eMule]', 'UDPPort', '$udpPort');
  updated = _withKeyInSection(
    updated,
    '[ExternalConnect]',
    'ECPort',
    '$ecPort',
  );
  return _withKeyInSection(updated, '[AmuleApi]', 'HttpPort', '$apiPort');
}

String _withKeyInSection(
  String confText,
  String section,
  String key,
  String value,
) {
  final lines = confText.split('\n');
  var inSection = false;
  var header = -1;
  for (var i = 0; i < lines.length; i++) {
    final trimmed = lines[i].trim();
    if (trimmed.startsWith('[') && trimmed.endsWith(']')) {
      if (inSection) break;
      inSection = trimmed == section;
      if (inSection) header = i;
      continue;
    }
    if (inSection && lines[i].startsWith('$key=')) {
      // A file written with CRLF (wxFileConfig on Windows) stays CRLF.
      final eol = lines[i].endsWith('\r') ? '\r' : '';
      lines[i] = '$key=$value$eol';
      return lines.join('\n');
    }
  }
  if (header < 0) return confText;
  final eol = lines[header].endsWith('\r') ? '\r' : '';
  lines.insert(header + 1, '$key=$value$eol');
  return lines.join('\n');
}

/// The person's Downloads folder, or null if it is not known where it is.
///
/// macOS `~/Downloads`; Windows `%USERPROFILE%\Downloads`; Linux the
/// `XDG_DOWNLOAD_DIR` of `user-dirs.dirs` ([xdgUserDirs], the file's text,
/// null if missing), otherwise `~/Downloads`. An `XDG_DOWNLOAD_DIR` equal to
/// the home means «folder disabled» (xdg-user-dirs), and is not used: the
/// files would end up scattered across the home.
String? desktopDownloadsDir({
  required String operatingSystem,
  required Map<String, String> environment,
  String? xdgUserDirs,
}) {
  if (operatingSystem == 'windows') {
    final profile = environment['USERPROFILE'];
    return profile == null || profile.isEmpty ? null : '$profile\\Downloads';
  }
  final home = environment['HOME'];
  if (home == null || home.isEmpty) return null;
  if (operatingSystem == 'linux' && xdgUserDirs != null) {
    final path = _xdgDownloadDir(xdgUserDirs, home);
    if (path != null) {
      final normalized = path.endsWith('/')
          ? path.substring(0, path.length - 1)
          : path;
      if (normalized.startsWith('/') && normalized != home) return normalized;
    }
  }
  return '$home/Downloads';
}

// `user-dirs.dirs` is a shell file that `xdg-user-dirs-update` writes quoted,
// but the person can edit it by hand: indented lines, an unquoted value, a
// trailing `# comment`, `\"` and `\$` in the path. Only an unescaped leading
// `$HOME` is expanded, as the shell does. The last assignment wins, as in the
// shell; null without any readable one.
String? _xdgDownloadDir(String userDirs, String home) {
  const key = 'XDG_DOWNLOAD_DIR=';
  String? found;
  for (final line in userDirs.split('\n')) {
    final trimmed = line.trim();
    if (!trimmed.startsWith(key)) continue;
    found = _shellValue(trimmed.substring(key.length), home) ?? found;
  }
  return found;
}

String? _shellValue(String text, String home) {
  final quoted = text.startsWith('"');
  final out = StringBuffer();
  for (var i = quoted ? 1 : 0; i < text.length; i++) {
    final char = text[i];
    if (char == r'\' && i + 1 < text.length) {
      out.write(text[++i]);
    } else if (quoted && char == '"') {
      return out.toString();
    } else if (!quoted && (char == ' ' || char == '\t')) {
      break;
    } else if (char == r'$' && out.isEmpty && text.startsWith(r'$HOME', i)) {
      out.write(home);
      i += 4;
    } else {
      out.write(char);
    }
  }
  // A quote opened and never closed: the shell would not read it.
  return quoted ? null : out.toString();
}

/// The person's `user-dirs.dirs` on Linux, or null without a home.
///
/// An empty or relative `XDG_CONFIG_HOME` counts as absent (XDG Base
/// Directory): `export XDG_CONFIG_HOME=` does not mean «the current folder».
String? xdgUserDirsPath(Map<String, String> environment) {
  final configHome = environment['XDG_CONFIG_HOME'];
  if (configHome != null && configHome.startsWith('/')) {
    return '$configHome/user-dirs.dirs';
  }
  final home = environment['HOME'];
  return home == null || home.isEmpty ? null : '$home/.config/user-dirs.dirs';
}

/// Where amuled puts the finished files (`IncomingDir`): `Incoming` in the
/// data folder, next to `Temp`, private.
///
/// Never a folder of the person's: amuled **always** shares `IncomingDir`
/// (`SharedFileList.cpp`, aMule 3.2.0), and any file someone put there by
/// hand — or another program saved there — would end up published on eD2k
/// and Kad. A copy goes into the person's folder, as on Android: see
/// [desktopExportDirPath].
String desktopIncomingDirPath({
  required String configDirPath,
  required String separator,
}) => '$configDirPath${separator}Incoming';

/// Where the copies of the finished files go: the folder [folderName] inside
/// [downloadsDirPath], where the person looks for them. Null without either:
/// copies turned off in the app's configuration (`export: null`), or a
/// Downloads folder that cannot be found.
String? desktopExportDirPath({
  required String? downloadsDirPath,
  required String? folderName,
  required String separator,
}) => downloadsDirPath == null || folderName == null
    ? null
    : '$downloadsDirPath$separator$folderName';

/// The `[eMule] IncomingDir=` of an `amule.conf`: where an amuled already
/// running, started with the configuration of the time, writes. Null without
/// the line.
String? incomingDirOf(String confText) {
  var inSection = false;
  for (final line in confText.split('\n')) {
    final trimmed = line.trim();
    if (trimmed.startsWith('[') && trimmed.endsWith(']')) {
      inSection = trimmed == '[eMule]';
    } else if (inSection && trimmed.startsWith('IncomingDir=')) {
      return _fromAmuleConfPath(trimmed.substring('IncomingDir='.length));
    }
  }
  return null;
}

/// The finished files' folder as the app shows it: the copies' one
/// ([exportDirPath]) when there is one; otherwise `Incoming`
/// ([incomingDirPath]), which is the fallback to report if copies were wanted
/// ([exportWanted]) and the folder could not be created.
///
/// With a folder chosen by the person ([chosenDirPath]) it is `chosen` if the
/// copies go there, `unavailable` if they go to the usual folder meanwhile:
/// whoever looks for the files in theirs would not find them, and would not
/// know why. As on Android, [SaveFolder.name] is the chosen folder's name.
SaveFolder desktopSaveFolder({
  required String incomingDirPath,
  required String? exportDirPath,
  required bool exportWanted,
  String? chosenDirPath,
  bool canChoose = false,
  bool copiesHalted = false,
  String separator = '/',
}) => SaveFolder(
  kind: switch (exportDirPath) {
    null when exportWanted => SaveFolderKind.fallback,
    final path? when chosenDirPath != null && path == chosenDirPath =>
      SaveFolderKind.chosen,
    _ when chosenDirPath != null && exportWanted => SaveFolderKind.unavailable,
    _ => SaveFolderKind.downloads,
  },
  name: chosenDirPath
      ?.split(separator)
      .lastWhere((segment) => segment.isNotEmpty, orElse: () => chosenDirPath),
  path: exportDirPath ?? incomingDirPath,
  canChoose: canChoose && exportWanted,
  copiesHalted: copiesHalted,
);

/// The desktop engine's folders, as [DesktopDaemonService] decided them: where
/// amuled writes, where the copies go and where the ledger of the copies made
/// is kept.
class DesktopFolders {
  const DesktopFolders({
    required this.dataDirPath,
    required this.incomingDirPath,
    required this.exportDirPath,
    required this.exportWanted,
    this.defaultExportDirPath,
    this.chosenExportDirPath,
    this.verified = true,
  });

  /// The engine's data folder (`amule.conf`, `Temp`, `Incoming`).
  final String dataDirPath;

  /// Where amuled actually writes the finished files.
  final String incomingDirPath;

  /// The copies' folder, created; null if copies are off or the folder could
  /// not be created.
  final String? exportDirPath;

  /// Copies are on in the app's configuration.
  final bool exportWanted;

  /// The usual folder under Downloads, created or not; null if copies are off
  /// or Downloads cannot be found.
  final String? defaultExportDirPath;

  /// The folder the person chose, reachable or not; null without a choice.
  final String? chosenExportDirPath;

  /// False while the copies' folder is only the expected one (the chosen one,
  /// or the usual one), not yet looked at on disk: it is shown, but nothing is
  /// copied there and no other one can be chosen. Looking at it can take a
  /// while (a network disk that does not answer), and the first frame does not
  /// wait for it.
  final bool verified;

  /// The same folders, with amuled writing into [path]: an amuled adopted at
  /// start, started with another `amule.conf`.
  DesktopFolders withIncomingDirPath(String path) => DesktopFolders(
    dataDirPath: dataDirPath,
    incomingDirPath: path,
    exportDirPath: exportDirPath,
    exportWanted: exportWanted,
    defaultExportDirPath: defaultExportDirPath,
    chosenExportDirPath: chosenExportDirPath,
    verified: verified,
  );
}

/// A non-empty file is not enough: it can hold the password of secrets that
/// are gone (a reset keychain, another build on the same folder), and without
/// rewriting it the login would be refused forever.
bool adminPasswordNeedsApplying({
  required bool passwordsFileHasContent,
  required bool apiApplied,
}) => !passwordsFileHasContent || !apiApplied;

/// What to do, at the app's start, with a desktop engine already running, or
/// not.
enum DesktopStartAction {
  /// Nothing running: start it.
  startFresh,

  /// Our daemon, with today's secrets: keep it.
  adopt,

  /// Our daemon, but with old secrets (a reset keychain): it must be stopped
  /// and restarted, or it refuses every login.
  replaceStale,

  /// An `amuleapi` on our folder without its `amuled`: if amuled dies amuleapi
  /// can stay alive holding the port (docs/vendor/amule.md), and the engine
  /// would never start again. Stop it and start over.
  replaceOrphanApi,

  /// Something not proven ours is on the port: leave it alone.
  leaveAlone,

  /// There is a `muleLock` and whose it is cannot be proven (the process list
  /// cannot be read): deleting it could start a second amuled next to a live
  /// one. Do not start.
  lockNotProvable,
}

/// The decision at start, and whether the `amuleapi` password must be
/// rewritten.
typedef DesktopStartDecision = ({
  DesktopStartAction action,
  bool resetAdminPassword,
});

/// The decision at start. [ourDaemonRunning] is a live `amuled` on our
/// configuration folder (see [isOurDaemonCommand]), [ourOrphanApiRunning] an
/// `amuleapi` on the same folder (see [isOurApiCommand]);
/// [currentPasswordAccepted] is a successful login with today's password.
/// [ownershipProvable] is false when the process list with its command lines
/// cannot be read (on Windows PowerShell gives it, and it can be missing or
/// blocked): then nothing is adopted and nothing is stopped.
///
/// Before, an open port was enough to do nothing: a daemon left running by
/// the previous start kept the old password, and the login was refused
/// forever.
///
/// `resetAdminPassword`: the login was refused with the password already
/// marked as applied. It means `amuleapi-passwords` holds another one (two
/// builds with different keychains on the same folder): restarting without
/// rewriting it would have it refused again, forever.
DesktopStartDecision desktopStartAction({
  required bool apiPortOpen,
  required bool ownershipProvable,
  required bool muleLockPresent,
  required bool ourDaemonRunning,
  required bool ourOrphanApiRunning,
  required bool secretsApplied,
  required bool currentPasswordAccepted,
}) {
  DesktopStartDecision only(DesktopStartAction action) =>
      (action: action, resetAdminPassword: false);
  if (!ownershipProvable) {
    if (muleLockPresent) return only(DesktopStartAction.lockNotProvable);
    return only(
      apiPortOpen
          ? DesktopStartAction.leaveAlone
          : DesktopStartAction.startFresh,
    );
  }
  if (ourDaemonRunning) {
    if (apiPortOpen && secretsApplied && currentPasswordAccepted) {
      return only(DesktopStartAction.adopt);
    }
    return (
      action: DesktopStartAction.replaceStale,
      resetAdminPassword:
          apiPortOpen && secretsApplied && !currentPasswordAccepted,
    );
  }
  if (ourOrphanApiRunning) return only(DesktopStartAction.replaceOrphanApi);
  return only(
    apiPortOpen ? DesktopStartAction.leaveAlone : DesktopStartAction.startFresh,
  );
}

/// Why the engine does not start, when the decision at start is to leave what
/// is there alone; null when it goes ahead. These are the cases where
/// something outside the engine — another process on the port, a `muleLock`
/// whose owner cannot be proven — keeps it from starting: without saying so
/// the app showed an engine running that never answered.
EngineFailure? desktopStartFailure(DesktopStartAction action) =>
    switch (action) {
      DesktopStartAction.leaveAlone => EngineFailure.portInUse,
      DesktopStartAction.lockNotProvable => EngineFailure.staleLock,
      DesktopStartAction.startFresh ||
      DesktopStartAction.adopt ||
      DesktopStartAction.replaceStale ||
      DesktopStartAction.replaceOrphanApi => null,
    };

/// The pid `amuled` writes in `muleLock`: the first line is the pid, the
/// second the program's name. `null` if the file does not have that shape.
int? pidFromMuleLock(String text) {
  final lines = text.split('\n');
  if (lines.length < 2 || lines[1].trim() != 'amuled') return null;
  final pid = int.tryParse(lines[0].trim());
  return pid != null && pid > 0 ? pid : null;
}

/// True if [commandLine] (as `ps -o command=` prints it) is an `amuled`
/// launched on the folder [configDir]. It is the proof needed before sending a
/// signal to a pid read from a file: a pid reused by another program, or an
/// `amuled` of another user of the app, does not pass.
///
/// The arguments are not split on spaces: on macOS the folder sits under
/// `Application Support`.
bool isOurDaemonCommand({
  required String commandLine,
  required String configDir,
  required String separator,
}) => _isOurCommand('amuled', commandLine, configDir, separator);

/// Like [isOurDaemonCommand], for `amuleapi`. amuled launches it with the
/// folder followed by the separator (`--config-dir=<folder>/`, seen with
/// `ps`), and amuleapi writes no pid file: the command line is the only proof.
bool isOurApiCommand({
  required String commandLine,
  required String configDir,
  required String separator,
}) => _isOurCommand('amuleapi', commandLine, configDir, separator);

bool _isOurCommand(
  String binary,
  String commandLine,
  String configDir,
  String separator,
) {
  if (separator == r'\') {
    return _isOurWindowsCommand(binary, commandLine, configDir);
  }
  for (final dir in [configDir, '$configDir$separator']) {
    final flag = ' --config-dir=$dir';
    final at = commandLine.indexOf(flag);
    if (at <= 0) continue;
    final executable = commandLine.substring(0, at);
    final rest = commandLine.substring(at + flag.length);
    if ((executable == binary || executable.endsWith('$separator$binary')) &&
        (rest.isEmpty || rest.startsWith(' '))) {
      return true;
    }
  }
  return false;
}

// On Windows the command line is the one the process received, with the
// quotes of whoever launched it: amuled launches amuleapi with every argument
// quoted and the folder followed by `\` (`"--config-dir=C:\...\amule\\"`,
// seen on 2026-11-15), Dart quotes only what has spaces. It is split into
// arguments as Windows does, and those are compared; ignoring case, like the
// Windows file system.
bool _isOurWindowsCommand(String binary, String commandLine, String configDir) {
  final arguments = windowsCommandLineArguments(commandLine);
  if (arguments.isEmpty) return false;
  final executable = arguments.first.toLowerCase();
  final name = executable.substring(
    executable.lastIndexOf(RegExp(r'[\\/]')) + 1,
  );
  if (name != binary && name != '$binary.exe') return false;
  final dir = configDir.toLowerCase();
  return arguments
      .skip(1)
      .map((argument) => argument.toLowerCase())
      .any(
        (argument) =>
            argument == '--config-dir=$dir' ||
            argument == '--config-dir=$dir\\',
      );
}

/// The arguments of a Windows command line, split with the rules of
/// `CommandLineToArgvW`: spaces outside quotes separate, and a run of `\`
/// counts only before a quote (2n become n and the quote opens or closes,
/// 2n+1 become n and a literal quote).
List<String> windowsCommandLineArguments(String commandLine) {
  final arguments = <String>[];
  final current = StringBuffer();
  var inQuotes = false;
  var started = false;
  var backslashes = 0;
  for (final char in commandLine.split('')) {
    if (char == r'\') {
      backslashes++;
      started = true;
      continue;
    }
    if (char == '"') {
      current.write(r'\' * (backslashes ~/ 2));
      if (backslashes.isOdd) {
        current.write('"');
      } else {
        inQuotes = !inQuotes;
      }
      backslashes = 0;
      started = true;
      continue;
    }
    current.write(r'\' * backslashes);
    backslashes = 0;
    if ((char == ' ' || char == '\t') && !inQuotes) {
      if (started) arguments.add(current.toString());
      current.clear();
      started = false;
      continue;
    }
    current.write(char);
    started = true;
  }
  current.write(r'\' * backslashes);
  if (started) arguments.add(current.toString());
  return arguments;
}

/// The command line of process [pid] in a list like [ourApiPids]'s; null if
/// it is not in the list.
String? commandLineOf({required String psOutput, required int pid}) {
  for (final line in LineSplitter.split(psOutput)) {
    final match = RegExp(r'^\s*(\d+)\s+(.*)$').firstMatch(line);
    if (match != null && int.parse(match.group(1)!) == pid) {
      return match.group(2)!.trim();
    }
  }
  return null;
}

/// How long to wait for the process list. PowerShell takes a second; a stalled
/// WMI never answers, and without a ceiling the start stayed stuck with no
/// failure to show, and the exit with it.
const Duration processListTimeout = Duration(seconds: 15);

/// The output of the process [start] launches (the process list: `ps`, or
/// PowerShell on Windows), or null if it does not start, exits with an error
/// or does not finish within [timeout] — then it is killed. Null means
/// «nothing is proven», never «no process».
Future<String?> readProcessList(
  Future<Process> Function() start, {
  required Duration timeout,
}) async {
  final Process process;
  try {
    process = await start();
  } on ProcessException {
    return null;
  }
  unawaited(process.stderr.drain<void>());
  final output = process.stdout
      .transform(const Utf8Decoder(allowMalformed: true))
      .join();
  final code = await process.exitCode.timeout(
    timeout,
    onTimeout: () {
      process.kill(ProcessSignal.sigkill);
      return -1;
    },
  );
  if (code != 0) return null;
  return await output;
}

/// The pids of the `amuleapi`s on our folder, from the output of
/// `ps -A -o pid=,command=` (one line per process: pid, space, command; on
/// Windows the same format, written by PowerShell, with CRLF lines).
List<int> ourApiPids({
  required String psOutput,
  required String configDir,
  required String separator,
}) {
  final pids = <int>[];
  for (final line in LineSplitter.split(psOutput)) {
    final match = RegExp(r'^\s*(\d+)\s+(.*)$').firstMatch(line);
    if (match == null) continue;
    if (isOurApiCommand(
      commandLine: match.group(2)!.trim(),
      configDir: configDir,
      separator: separator,
    )) {
      pids.add(int.parse(match.group(1)!));
    }
  }
  return pids;
}

/// What to do with a finished file on the desktop: open it with the system's
/// default app, or show it in its folder.
enum DesktopFileAction { open, reveal }

/// The command that performs [DesktopFileAction] on [operatingSystem]; `null`
/// on a system we do not know.
///
/// [trustExitCode] is false on Windows: `explorer` exits with `1` even when it
/// opened, and the code means nothing. Elsewhere a non-zero code is «no app
/// for this file» (`open` 1, `xdg-open` 3).
///
/// Linux has no common way to select a file in the file manager: the folder
/// holding it is opened.
({String executable, List<String> arguments, bool trustExitCode})?
desktopFileCommand({
  required String operatingSystem,
  required DesktopFileAction action,
  required String filePath,
  required String folderPath,
}) => switch ((operatingSystem, action)) {
  ('macos', DesktopFileAction.open) => (
    executable: 'open',
    arguments: [filePath],
    trustExitCode: true,
  ),
  ('macos', DesktopFileAction.reveal) => (
    executable: 'open',
    arguments: ['-R', filePath],
    trustExitCode: true,
  ),
  ('linux', DesktopFileAction.open) => (
    executable: 'xdg-open',
    arguments: [filePath],
    trustExitCode: true,
  ),
  ('linux', DesktopFileAction.reveal) => (
    executable: 'xdg-open',
    arguments: [folderPath],
    trustExitCode: true,
  ),
  ('windows', DesktopFileAction.open) => (
    executable: 'explorer',
    arguments: [filePath],
    trustExitCode: false,
  ),
  ('windows', DesktopFileAction.reveal) => (
    executable: 'explorer',
    arguments: ['/select,$filePath'],
    trustExitCode: false,
  ),
  _ => null,
};

/// The path of the finished file [fileName] in the folder [folderPath] where
/// the engine puts the finished files; `null` if [fileName] is not a file
/// name.
///
/// The name comes from the P2P network: a slash or a `..` would lead out of
/// the folder, and opening it would open a file that is not the one
/// downloaded.
String? desktopFinishedFilePath({
  required String folderPath,
  required String fileName,
  required String separator,
}) {
  if (fileName.isEmpty ||
      fileName == '.' ||
      fileName == '..' ||
      fileName.contains('/') ||
      fileName.contains(r'\')) {
    return null;
  }
  return '$folderPath$separator$fileName';
}

/// What the system would run or install instead of showing it, on the three
/// desktops. Fake films with a program inside also come from a P2P network: a
/// tap to open a file must not become a launch. The folder can still be
/// shown in the file manager, but the file is not opened with a button of
/// ours. The same refusals as Android's (`canOpenFile` in Kotlin), plus the
/// desktops' own.
const Set<String> _neverOpenedOnDesktop = {
  // Android and Java.
  'apk', 'apks', 'apkm', 'xapk', 'aab', 'dex', 'jar',
  // Windows.
  'exe', 'msi', 'msix', 'msixbundle', 'appx', 'appxbundle', 'appinstaller',
  'application', 'appref-ms', 'bat', 'cmd', 'com', 'scr', 'pif', 'lnk', 'url',
  'ps1', 'psm1', 'vbs', 'vbe', 'js', 'jse', 'wsf', 'wsh', 'hta', 'cpl', 'msc',
  'reg', 'inf', 'chm', 'scf', 'gadget', 'vhd', 'vhdx',
  // macOS.
  'app', 'command', 'tool', 'terminal', 'pkg', 'mpkg', 'dmg', 'scpt', 'scptd',
  'applescript', 'workflow', 'action', 'webloc', 'inetloc', 'fileloc',
  'prefpane', 'saver', 'mobileconfig',
  // Linux and scripts.
  'sh', 'bash', 'zsh', 'csh', 'ksh', 'fish', 'run', 'bin', 'appimage',
  'desktop', 'deb', 'rpm', 'snap', 'flatpak', 'flatpakref', 'py', 'pyw', 'pl',
  'rb',
  // Pages the browser would run, with scripts inside.
  'html', 'htm', 'xhtml', 'xht', 'shtml', 'svg', 'svgz', 'mht', 'mhtml',
};

/// True if [fileName] may be opened with the system's default app. Trailing
/// dots and spaces do not count: `film.exe ` is still an `.exe` (Windows strips
/// them from the name).
bool desktopCanOpenFile(String fileName) {
  final trimmed = fileName.replaceFirst(RegExp(r'[ .]+$'), '');
  final dot = trimmed.lastIndexOf('.');
  final extension = dot < 0 ? '' : trimmed.substring(dot + 1).toLowerCase();
  return !_neverOpenedOnDesktop.contains(extension);
}

/// Opens [filePath], or shows it in its folder, with the system's program.
/// True if it worked, as far as the command says.
///
/// The shell of [desktopFileCommand]: it is here, and not in the gateway,
/// because this is where the platform question is asked. A command still
/// running after a few seconds has opened something: `xdg-open` without a
/// desktop environment launches the program and waits for it to exit.
Future<bool> launchDesktopFile(
  DesktopFileAction action,
  String filePath,
) async {
  final command = desktopFileCommand(
    operatingSystem: Platform.operatingSystem,
    action: action,
    filePath: filePath,
    folderPath: File(filePath).parent.path,
  );
  if (command == null) return false;
  try {
    final process = await Process.start(command.executable, command.arguments);
    unawaited(process.stdout.drain<void>());
    unawaited(process.stderr.drain<void>());
    final code = await process.exitCode.timeout(
      const Duration(seconds: 5),
      onTimeout: () => 0,
    );
    return !command.trustExitCode || code == 0;
  } on ProcessException {
    return false;
  }
}

/// One way to copy a finished file into the copies' folder: a system command,
/// or (`null`) Dart's copy, `File.copy`.
typedef DesktopCopyCommand = ({String executable, List<String> arguments});

/// The ways to copy [sourcePath] to [targetPath] on [operatingSystem], in
/// order: if one fails the next is tried.
///
/// An independent copy that costs no space where the disk allows it: on macOS
/// `cp -c` (an APFS clone; where cloning is not possible — another volume,
/// HFS+ — macOS 27's `cp` copies by itself, tried on 2026-11-14, and Dart's
/// copy remains for a `cp` that failed instead); on Linux `cp --reflink=auto`
/// (Btrfs, XFS: a reflink; elsewhere a real copy), and Dart's copy for a `cp`
/// that is missing or does not know the option (busybox); on Windows Dart's
/// copy. Never a hard link nor a symbolic link: whoever edited their copy
/// would change the file the engine shares.
///
/// `cp` by absolute path, like `ps`: one put earlier in the `PATH` by another
/// program would decide what lands in the person's folder.
List<DesktopCopyCommand?> desktopCopyCommands({
  required String operatingSystem,
  required String sourcePath,
  required String targetPath,
}) => switch (operatingSystem) {
  'macos' => [
    (executable: '/bin/cp', arguments: ['-c', sourcePath, targetPath]),
    null,
  ],
  'linux' => [
    (
      executable: '/bin/cp',
      arguments: ['--reflink=auto', sourcePath, targetPath],
    ),
    null,
  ],
  _ => [null],
};

/// Copies [sourcePath] to [targetPath] with the first of the
/// [desktopCopyCommands] that succeeds. True if the copy is there. The shell
/// of the decision: it is here because this is where the platform question is
/// asked.
///
/// When [abandon] completes (the app is quitting) the running `cp` is stopped
/// and the next way is not tried: left running it would go on writing after
/// the app is gone. Dart's copy cannot be interrupted, and dies with the app.
Future<bool> copyDesktopFile(
  String sourcePath,
  String targetPath, {
  Future<void>? abandon,
}) async {
  final commands = desktopCopyCommands(
    operatingSystem: Platform.operatingSystem,
    sourcePath: sourcePath,
    targetPath: targetPath,
  );
  var abandoned = false;
  Process? running;
  unawaited(
    abandon?.then((_) {
      abandoned = true;
      running?.kill();
    }),
  );
  for (final command in commands) {
    if (abandoned) return false;
    try {
      if (command == null) {
        await File(sourcePath).copy(targetPath);
        return true;
      }
      final process = running = await Process.start(
        command.executable,
        command.arguments,
      );
      if (abandoned) process.kill();
      unawaited(process.stdout.drain<void>());
      unawaited(process.stderr.drain<void>());
      final code = await process.exitCode;
      running = null;
      if (code == 0 && !abandoned) return true;
    } on FileSystemException {
      // The next way, if any.
    } on ProcessException {
      // The next way, if any.
    }
  }
  return false;
}

/// The command that marks [filePath] as downloaded from the Internet on
/// [operatingSystem], or null where it is not needed. On macOS the
/// `com.apple.quarantine` attribute, which Safari and the browsers set:
/// without it a `.zip` with an `.app` inside, opened from the app, would
/// extract it without quarantine and Gatekeeper would never check it. The
/// value is `flags;hex time;agent;id`: `0081` is «downloaded» (0x0001) plus
/// the bit today's browsers set with it (0x0080), with the time [now]; the
/// agent stays empty, because the plugin carries no app's name, and so does
/// the id. Nothing on Linux and Windows: Windows would look at the Mark of
/// the Web, an NTFS stream, to be decided when the runner exists.
({String executable, List<String> arguments})? desktopQuarantineCommand({
  required String operatingSystem,
  required String filePath,
  required DateTime now,
}) => operatingSystem == 'macos'
    ? (
        executable: '/usr/bin/xattr',
        arguments: [
          '-w',
          'com.apple.quarantine',
          '0081;${(now.millisecondsSinceEpoch ~/ 1000).toRadixString(16)};;',
          filePath,
        ],
      )
    : null;

/// Marks [filePath] as downloaded from the Internet: the shell of
/// [desktopQuarantineCommand]. True if it worked, or if it is not needed here.
Future<bool> quarantineDesktopFile(String filePath) async {
  final command = desktopQuarantineCommand(
    operatingSystem: Platform.operatingSystem,
    filePath: filePath,
    now: DateTime.now(),
  );
  if (command == null) return true;
  try {
    final result = await Process.run(command.executable, command.arguments);
    return result.exitCode == 0;
  } on ProcessException {
    return false;
  }
}

/// The command that removes `com.apple.quarantine` from the engine binaries
/// the app carries in its bundle, or null where it is not needed or the
/// bundle is not recognised. An `.app` copied from a downloaded DMG has the
/// quarantine on every file, and Gatekeeper kills a quarantined `amuled` at
/// `exec` (exit 137, no window): «Open Anyway» approves the app, not the
/// binaries it launches, which in the app's seal are resources and not nested
/// code. By the time we get here the person has already approved the app, and
/// these files are covered by its seal.
///
/// Only on macOS, only if [binaryDir] is the bundle's `Contents/Resources/bin`
/// (where `bundle-macos` puts them), and only it and the `libs` beside it:
/// nothing else, and never a file of the person's. Only that attribute (`-d`,
/// not `-c`, which would clear every attribute), recursive (`-r`) and on the
/// links themselves (`-s`), so a link does not lead out of the two folders. A
/// file without the attribute is not an error: it can run at every start.
/// `xattr` by absolute path, like `cp` and `caffeinate`.
///
/// Coupled with [desktopBinaryDirs] and with `engine_binaries.sh
/// bundle-macos`: if the binaries move out of `Contents/Resources/bin`, this
/// returns null for the new folder and the quarantine silently stays, so the
/// target moves with them.
({String executable, List<String> arguments})?
desktopEngineUnquarantineCommand({
  required String operatingSystem,
  required String binaryDir,
  required String separator,
}) {
  final bundleBin = '${separator}Contents${separator}Resources${separator}bin';
  if (operatingSystem != 'macos' || !binaryDir.endsWith(bundleBin)) {
    return null;
  }
  final resources = _parentOf(binaryDir, separator);
  return (
    executable: '/usr/bin/xattr',
    arguments: [
      '-d',
      '-r',
      '-s',
      'com.apple.quarantine',
      binaryDir,
      '$resources${separator}libs',
    ],
  );
}

/// How long to wait for `xattr` on the engine binaries: they are some twenty
/// files, and a command that does not return must not hold the start.
const Duration engineUnquarantineTimeout = Duration(seconds: 15);

/// Removes the quarantine from the engine binaries in [binaryDir]: the shell
/// of [desktopEngineUnquarantineCommand]. True if it worked, or if it is not
/// needed here; an `xattr` that does not finish within
/// [engineUnquarantineTimeout] is killed. A failure stops nothing: the start
/// tries anyway, and if Gatekeeper kills amuled the start's failure says so,
/// as always.
Future<bool> unquarantineDesktopEngine(String binaryDir) async {
  final command = desktopEngineUnquarantineCommand(
    operatingSystem: Platform.operatingSystem,
    binaryDir: binaryDir,
    separator: Platform.pathSeparator,
  );
  if (command == null) return true;
  try {
    final process = await Process.start(command.executable, command.arguments);
    unawaited(process.stdout.drain<void>());
    unawaited(process.stderr.drain<void>());
    final code = await process.exitCode.timeout(
      engineUnquarantineTimeout,
      onTimeout: () {
        process.kill(ProcessSignal.sigkill);
        return -1;
      },
    );
    return code == 0;
  } on ProcessException {
    return false;
  }
}

/// Starts the `amuled` + `amuleapi` sidecar on the desktop platforms (macOS,
/// Linux, Windows), stops it when the app quits, and says why it did not start
/// or stopped by itself ([onFailure]). A daemon started here that exits by
/// itself, or one alive but stuck, is restarted once every ten minutes, then
/// the failure is reported: see [DesktopEngineWatchdog].
///
/// On Android the start is handled natively by `AmuleForegroundService` and
/// `AmuleDaemonRunner`; on the desktop this service prepares the
/// configuration folder, downloads `server.met` and `nodes.dat` over HTTPS if
/// missing, sets up `amule.conf` with this install's secrets and starts
/// `amuled` if the bundle has it.
class DesktopDaemonService {
  DesktopDaemonService({
    required this.config,
    required this._secrets,
    this.onEngineStarted,
    this.onFolders,
    this.onFailure,
    DateTime Function()? now,
    Logger? logger,
  }) : _now = now ?? DateTime.now,
       _logger = logger ?? silentLogger();

  /// Ports, sources of the bootstrap files and name of the data folder.
  final AmuleEngineConfig config;
  final EngineSecretRepository _secrets;

  String get apiHost => AmuleEndpoints.loopbackHost;
  int get apiPort => config.apiPort;

  /// A new daemon has started: whoever was waiting because of logins refused
  /// by the old one can retry at once.
  final void Function()? onEngineStarted;

  /// Where amuled actually puts the finished files and where their copies go:
  /// whoever shows the folder must not promise the one under Downloads when it
  /// could not be created, and whoever copies must know from where to where.
  final void Function(DesktopFolders folders)? onFolders;

  /// The engine did not start, or the daemon started exited without being
  /// stopped: whoever shows the engine's state must not call it running.
  final void Function(EngineFailure failure)? onFailure;
  final DateTime Function() _now;
  final Logger _logger;

  // On SIGTERM amuled saves credits, queues and routing table and stops
  // amuleapi: in tests it takes a second, longer with many files. Never a
  // second SIGTERM: it would kill it halfway (docs/vendor/amule.md).
  static const Duration _gracefulExitTimeout = Duration(seconds: 15);

  // Writing a password takes an instant: 15 s means stuck.
  static const Duration _adminPasswordTimeout = Duration(seconds: 15);

  // The stuck engine: how long to wait after the SIGTERM before the SIGKILL.
  // An amuled that answers (only amuleapi had died) saves in a second; a
  // stuck one will never exit.
  static const Duration _hungDaemonGrace = Duration(seconds: 5);

  // In tests amuleapi listens 2-3 s after amuled starts; a minute is already
  // a failure, which the reads will report.
  static const Duration _apiListeningTimeout = Duration(minutes: 1);

  // By absolute path, like `ps`: see [keepSystemAwake].
  static const String _caffeinate = '/usr/bin/caffeinate';

  // The `caffeinate` started by [keepSystemAwake], while it is needed.
  Future<Process>? _awake;

  Process? _daemonProcess;

  // True from when [stop] stops the child: its exit is wanted, and is not a
  // failure to show.
  bool _stopping = false;

  // The folder of the daemon this process started or adopted: that one, and
  // only that one, is what [stop] stops.
  Directory? _managedDir;

  // Watches the daemon of [_managedDir] from the end of the first start to
  // [stop].
  DesktopEngineWatchdog? _watchdog;

  /// Starts the desktop sidecar if the current platform is a desktop. A daemon
  /// already running is kept only if it is ours and accepts today's password:
  /// see [desktopStartAction].
  ///
  /// Returns when `amuleapi`'s port is listening, or when it is known it will
  /// not (a failure, already reported to [onFailure]; a minute gone by).
  ///
  /// Never throws: `AmuleEngine.start` does not await it, and nobody would see
  /// an error there. It is logged here, in one place.
  Future<void> ensureStarted() async {
    try {
      await _start();
    } catch (error, stackTrace) {
      _logger.e(
        'Desktop engine start failed',
        error: error,
        stackTrace: stackTrace,
      );
      // The `amuleapi` password not written (or timed out), a folder that
      // cannot be created: the daemon did not start.
      onFailure?.call(EngineFailure.gaveUp);
    }
    _watchIfManaged();
  }

  // Only a daemon of ours, started or adopted, and only once the start is
  // over: before that a closed port is expected. Only one: the restart goes
  // through [ensureStarted] again, and the earlier watchdog carries on.
  void _watchIfManaged() {
    if (_managedDir == null || _stopping || _watchdog != null) return;
    _watchdog = DesktopEngineWatchdog(
      probeHealthy: _isEngineHealthy,
      daemonAlive: _isManagedDaemonAlive,
      restart: _restartHungDaemon,
      giveUp: () => unawaited(_giveUpOnHungDaemon()),
    )..start();
  }

  Future<bool> _isEngineHealthy() async {
    final client = HttpClient()..connectionTimeout = engineHealthProbeTimeout;
    try {
      final request = await client.getUrl(
        Uri.http('$apiHost:$apiPort', '/api/v1/health'),
      );
      final response = await request.close().timeout(engineHealthProbeTimeout);
      final body = await response
          .transform(const Utf8Decoder(allowMalformed: true))
          .join()
          .timeout(engineHealthProbeTimeout);
      return engineHealthAnswerIsHealthy(
        statusCode: response.statusCode,
        body: body,
      );
    } catch (_) {
      return false;
    } finally {
      client.close(force: true);
    }
  }

  // The one started here is alive until its exit is seen; an adopted one is
  // looked for in the process list, and a list that cannot be read does not
  // prove it alive: it is not touched.
  Future<bool> _isManagedDaemonAlive() async {
    if (_daemonProcess != null) return true;
    final amuleDir = _managedDir;
    if (amuleDir == null) return false;
    final processes = await _processList();
    return processes != null && _ourDaemonPidIn(processes, amuleDir) != null;
  }

  // Stuck: kill it and start again the usual way, [ensureStarted], which also
  // stops an orphaned amuleapi (`replaceOrphanApi`). True if the engine is
  // ours again.
  //
  // Never throws, like [ensureStarted]: called from a timer, nobody would see
  // an error. An error is a failure to report, and the watching stops.
  Future<bool> _restartHungDaemon() async {
    final amuleDir = _managedDir;
    if (amuleDir == null || _stopping) return false;
    _logger.e(
      'Desktop engine stuck: /api/v1/health has not answered healthy for '
      '${engineHangThreshold.inSeconds} s with amuled alive. Stopping and '
      'restarting it',
    );
    try {
      if (!await _killHungDaemon(amuleDir)) {
        _logger.e('Stuck amuled did not exit: the engine does not restart');
        onFailure?.call(EngineFailure.gaveUp);
        return false;
      }
    } catch (error, stackTrace) {
      _logger.e(
        'Stopping the stuck desktop engine failed',
        error: error,
        stackTrace: stackTrace,
      );
      onFailure?.call(EngineFailure.gaveUp);
      return false;
    }
    // The app quitting meanwhile: nothing is restarted.
    if (_stopping) return false;
    _managedDir = null;
    await ensureStarted();
    return _managedDir != null && !_stopping;
  }

  // Exited by itself: its `muleLock` is certainly stale (it was our child,
  // and its exit was read), and it is deleted here, without waiting for the
  // process list to prove it: one that cannot be read would stop the restart
  // with `staleLock`. Then the usual way, [ensureStarted], which also stops
  // an orphaned amuleapi.
  //
  // Never throws, like [_restartHungDaemon].
  Future<void> _restartExitedDaemon(Directory amuleDir) async {
    _logger.e('Desktop amuled exited by itself: restarting it');
    try {
      final lock = File('${amuleDir.path}${Platform.pathSeparator}muleLock');
      if (lock.existsSync()) lock.deleteSync();
    } catch (error) {
      // The start is left to prove it stale from the process list.
      _logger.w('muleLock of the exited amuled not deleted', error: error);
    }
    if (_stopping) return;
    await ensureStarted();
    // Not restarted: [ensureStarted] reported the failure; there is nothing
    // left to watch, as after a failed restart from a hang.
    if (_managedDir == null && !_stopping) _watchdog?.stop();
  }

  // Stuck again shortly after the restart: no going round in circles. It is
  // stopped anyway, because at the app's next start an amuled that ignores
  // SIGTERM would stop that one too (`replaceStale` would not see it exit).
  // Never throws, like [_restartHungDaemon].
  Future<void> _giveUpOnHungDaemon() async {
    final amuleDir = _managedDir;
    _logger.e('Desktop engine stuck again after the restart: giving up');
    try {
      if (amuleDir != null && !_stopping) await _killHungDaemon(amuleDir);
    } catch (error, stackTrace) {
      _logger.e(
        'Stopping the stuck desktop engine failed',
        error: error,
        stackTrace: stackTrace,
      );
    }
    onFailure?.call(EngineFailure.gaveUp);
  }

  // A single SIGTERM, with which an amuled that still answers (only amuleapi
  // had died) saves and exits; a stuck amuled does not hear it (the signal
  // handler is the one that crashed), and after [_hungDaemonGrace] SIGKILL.
  // On Windows `taskkill /T /F` as always. True if it was seen exiting; then
  // its `muleLock`, which a forced exit leaves, is deleted here, as [stop]
  // does on Windows.
  Future<bool> _killHungDaemon(Directory amuleDir) async {
    final process = _daemonProcess;
    // Before the signal: the exit is ours, and whoever watches it must not
    // call it «exited by itself».
    _daemonProcess = null;
    final bool gone;
    if (process != null) {
      // Our child: until its exit is read the pid does not pass to anyone
      // else, and there is no need to prove it ours again.
      Future<bool> exitedWithin(Duration timeout) async =>
          await process.exitCode
              .then<int?>((code) => code)
              .timeout(timeout, onTimeout: () => null) !=
          null;
      await _terminate(process.pid);
      if (await exitedWithin(_hungDaemonGrace)) {
        gone = true;
      } else {
        await _terminate(process.pid, hard: true);
        gone = await exitedWithin(_gracefulExitTimeout);
      }
    } else {
      gone = await _terminateOurDaemon(amuleDir, killAfter: _hungDaemonGrace);
    }
    final lock = File('${amuleDir.path}${Platform.pathSeparator}muleLock');
    if (gone && lock.existsSync()) lock.deleteSync();
    return gone;
  }

  /// Keeps the Mac awake while the engine downloads: [wanted] true while
  /// something is in progress, false as soon as nothing is.
  ///
  /// Only **idle** sleep: the screen still turns off, and a closed lid or
  /// «Sleep» from the Apple menu put the Mac to sleep anyway — those are the
  /// choice of whoever uses it. With `caffeinate -i -w <pid>`, and not with a
  /// bridge to the runner: the engine is what knows whether it downloads, and
  /// the process ends by itself when the app exits, even if the app dies
  /// without going through [stop]. On Linux and Windows it does nothing yet.
  void keepSystemAwake(bool wanted) {
    if (!Platform.isMacOS || wanted == (_awake != null)) return;
    if (wanted) {
      final started = Process.start(_caffeinate, ['-i', '-w', '$pid']);
      _awake = started;
      unawaited(
        started.then(
          (_) => _logger.d('Mac kept awake: the engine is downloading'),
          onError: (Object error) {
            _logger.w('caffeinate not started', error: error);
            if (identical(_awake, started)) _awake = null;
          },
        ),
      );
      return;
    }
    final started = _awake;
    _awake = null;
    unawaited(
      started!.then(
        (process) {
          process.kill();
          _logger.d('Mac free to sleep again');
        },
        // It had not started: there is nothing to stop.
        onError: (Object _) {},
      ),
    );
  }

  /// Stops the daemon this process started or adopted, and waits for it to
  /// exit. To be called when the app quits: left running, at the next start it
  /// would have today's secrets, which tomorrow may no longer be the ones.
  ///
  /// Never throws, like [ensureStarted].
  Future<void> stop() async {
    // First of all: during the stop the port closes, and that is not a hang.
    _watchdog?.stop();
    keepSystemAwake(false);
    // Even with no daemon to stop: a start in progress (the first, or the
    // watchdog's restart) reads it before launching amuled, which would
    // otherwise outlive the app.
    _stopping = true;
    final amuleDir = _managedDir;
    if (amuleDir == null) return;
    try {
      final process = _daemonProcess;
      if (process != null) {
        // The child is stopped by pid, not by `muleLock`: just started,
        // amuled may not have written it yet.
        await _terminate(process.pid);
        final code = await process.exitCode.timeout(
          _gracefulExitTimeout,
          onTimeout: () {
            _logger.w('Desktop amuled did not exit in time');
            return -1;
          },
        );
        // An amuled terminated by force (Windows) does not delete `muleLock`.
        // At the next start it is proven stale from the process list, but if
        // that could not be read it would stop the engine (`lockNotProvable`):
        // this one is proven here, we have just terminated the tree ourselves.
        final lock = File('${amuleDir.path}${Platform.pathSeparator}muleLock');
        if (Platform.isWindows && code != -1 && lock.existsSync()) {
          lock.deleteSync();
        }
      } else if (!await _terminateOurDaemon(amuleDir)) {
        _logger.w('Desktop amuled did not exit in time');
      }
    } catch (error, stackTrace) {
      _logger.e(
        'Stopping the desktop engine failed',
        error: error,
        stackTrace: stackTrace,
      );
    }
  }

  Future<void> _start() async {
    if (!Platform.isMacOS && !Platform.isLinux && !Platform.isWindows) {
      return;
    }
    if (_daemonProcess != null || _managedDir != null) {
      return;
    }

    // Before the first await: `AmuleEngine.start` does not await this method,
    // but it gets this far before returning, and the first frame already says
    // where the files end up — the expected folder, read from the data files
    // alone. Looking at it on disk comes later, holding nothing up: see
    // [_verifyFolders].
    final amuleDir = _resolveDesktopConfigDir();
    final incomingDir = Directory(
      desktopIncomingDirPath(
        configDirPath: amuleDir.path,
        separator: Platform.pathSeparator,
      ),
    )..createSync(recursive: true);
    final expected = _expectedFolders(amuleDir, incomingDir.path);
    onFolders?.call(expected);
    final verified = _verifyFolders(expected);
    unawaited(verified.then((folders) => onFolders?.call(folders)));

    final secrets = await _secrets.loadOrCreate();

    final lockFile = File('${amuleDir.path}${Platform.pathSeparator}muleLock');
    // One list for both questions: on Windows each read is a PowerShell, a
    // good second.
    final processes = await _processList();
    final runningPid = processes == null
        ? null
        : _ourDaemonPidIn(processes, amuleDir);
    // Orphans are looked for only without amuled: with amuled alive amuleapi
    // is its child, and stops with it.
    final orphanApiPids = runningPid == null && processes != null
        ? ourApiPids(
            psOutput: processes,
            configDir: amuleDir.path,
            separator: Platform.pathSeparator,
          )
        : const <int>[];
    final portOpen = await _isApiPortOpen();
    final decision = desktopStartAction(
      apiPortOpen: portOpen,
      ownershipProvable: processes != null,
      muleLockPresent: lockFile.existsSync(),
      ourDaemonRunning: runningPid != null,
      ourOrphanApiRunning: orphanApiPids.isNotEmpty,
      secretsApplied: secrets.apiApplied,
      // One login only, and only when it can decide: every refusal counts
      // towards amuleapi's lockout.
      currentPasswordAccepted:
          runningPid != null &&
          portOpen &&
          secrets.apiApplied &&
          await _acceptsLogin(secrets.apiPassword),
    );
    final action = decision.action;
    switch (action) {
      case DesktopStartAction.adopt:
        _logger.i(
          'Desktop amuled already running (pid $runningPid): keeping it',
        );
        _managedDir = amuleDir;
        // It writes where amule.conf said when it started, which may not be
        // today's folder: an earlier amuled writing into the copies' folder
        // itself has nothing to copy.
        final confFile = File(
          '${amuleDir.path}${Platform.pathSeparator}amule.conf',
        );
        final running = confFile.existsSync()
            ? incomingDirOf(confFile.readAsStringSync())
            : null;
        // After the verified folders, which arrive first: two `then`s on the
        // same future are called in the order they were added.
        if (running != null) {
          unawaited(
            verified.then(
              (folders) =>
                  onFolders?.call(folders.withIncomingDirPath(running)),
            ),
          );
        }
        return;
      case DesktopStartAction.leaveAlone:
        _logger.w(
          'Port $apiPort held by a process not proven ours '
          '(neither amuled nor amuleapi on ${amuleDir.path}): the engine does '
          'not start',
        );
        onFailure?.call(desktopStartFailure(action)!);
        return;
      case DesktopStartAction.lockNotProvable:
        _logger.w(
          '${lockFile.path} exists and the process list cannot be read: '
          'whose it is cannot be proven, and the engine does not start. If no '
          'amuled is running, it must be deleted by hand',
        );
        onFailure?.call(desktopStartFailure(action)!);
        return;
      case DesktopStartAction.replaceOrphanApi:
      case DesktopStartAction.replaceStale:
      case DesktopStartAction.startFresh:
        break;
    }

    // Before stopping the old one: without binaries it could not be replaced.
    final binaries = _locateDesktopBinaries();
    if (binaries == null) {
      _logger.w('Desktop sidecar binaries (amuled/amuleapi) not found');
      onFailure?.call(EngineFailure.missingBinaries);
      return;
    }
    // Before any binary: [_ensureAdminPassword] launches amuleapi too, before
    // amuled.
    if (!await unquarantineDesktopEngine(binaries.amuled.parent.path)) {
      _logger.w(
        'Quarantine not removed from the binaries in '
        '${binaries.amuled.parent.path}',
      );
    }
    if (action == DesktopStartAction.replaceStale) {
      _logger.w(
        'Desktop amuled with old secrets (pid $runningPid): restarting',
      );
      if (!await _terminateOurDaemon(amuleDir)) {
        _logger.e('Old desktop amuled did not exit: the engine does not start');
        onFailure?.call(EngineFailure.gaveUp);
        return;
      }
    }
    if (action == DesktopStartAction.replaceOrphanApi) {
      _logger.w('Orphaned amuleapi on our folder ($orphanApiPids): restarting');
      for (final pid in orphanApiPids) {
        if (!await _terminateIfStillOurs(
          pid,
          (candidate) => _isOurApiPid(candidate, amuleDir),
        )) {
          _logger.e(
            'Orphaned amuleapi did not exit: the engine does not start',
          );
          onFailure?.call(EngineFailure.gaveUp);
          return;
        }
      }
    }

    final tempDir = Directory('${amuleDir.path}${Platform.pathSeparator}Temp')
      ..createSync(recursive: true);

    await _downloadMissingBootstrapFilesQuietly(amuleDir);
    _writeOrUpdateConfig(
      amuleDir: amuleDir,
      tempDir: tempDir,
      incomingDir: incomingDir,
      amuleapiBin: binaries.amuleapi,
      ecPasswordDigest: secrets.ecPasswordDigest,
    );
    await _ensureAdminPassword(
      amuleDir: amuleDir,
      amuleapiBin: binaries.amuleapi,
      secrets: secrets,
      force: decision.resetAdminPassword,
    );

    // Here the lock is proven stale: its pid is not an amuled of ours.
    if (lockFile.existsSync()) {
      lockFile.deleteSync();
    }

    // The app quitting during the start: [stop] had nothing to stop yet.
    if (_stopping) return;
    _logger.i('Starting desktop sidecar ${binaries.amuled.path}');
    final process = await Process.start(
      binaries.amuled.path,
      ['--config-dir=${amuleDir.path}', '--log-stdout'],
      workingDirectory: amuleDir.path,
      environment: {'HOME': amuleDir.path},
    );
    _daemonProcess = process;
    _managedDir = amuleDir;
    _drain(process, 'amuled');
    // The quit arrived during `Process.start`, and [stop] has already
    // returned: stop it here, as it would have.
    if (_stopping) {
      await _terminate(process.pid);
      return;
    }
    onEngineStarted?.call();

    unawaited(
      process.exitCode.then((code) {
        _logger.w('Desktop amuled exited with code $code');
        if (identical(_daemonProcess, process)) {
          _daemonProcess = null;
          _managedDir = null;
          // Exited by itself, once the start was over (before that there is
          // no watchdog): restart it without reporting the failure, like a
          // hang, and on the same budget. On 2026-11-18 amuled 3.2.0 crashed
          // this way while downloads were being removed
          // (docs/vendor/amule.md).
          final watchdog = _watchdog;
          if (!_stopping &&
              watchdog != null &&
              watchdog.daemonExited() == DesktopWatchdogAction.restart) {
            unawaited(_restartExitedDaemon(amuleDir));
            return;
          }
          // Nothing left to watch, nor to restart.
          _watchdog?.stop();
          // Exited by itself: without saying so the app showed it running
          // forever.
          if (!_stopping) onFailure?.call(EngineFailure.gaveUp);
        }
      }),
    );

    // amuled starts amuleapi by itself, and the port opens a few seconds
    // later: whoever awaits [ensureStarted] to start reading must not find it
    // closed. Without this, the first logins and the first stream ended up in
    // the log as «Connection refused» at every start (2026-11-14). With a
    // ceiling: an amuleapi that never opens the port will be reported by the
    // readers, with their own start wait, instead of staying silent here.
    final deadline = _now().add(_apiListeningTimeout);
    while (identical(_daemonProcess, process) &&
        _now().isBefore(deadline) &&
        !await _isApiPortOpen()) {
      await Future<void>.delayed(const Duration(milliseconds: 250));
    }
  }

  // A child's pipes must be read: when full, the child blocks at its next
  // write, and `amuled --log-stdout` writes at every event. The logger drops
  // them outside debug (see `buildAppLogger()`), but reading them is needed
  // anyway.
  void _drain(Process process, String name) {
    for (final stream in [process.stdout, process.stderr]) {
      stream
          .transform(const Utf8Decoder(allowMalformed: true))
          .transform(const LineSplitter())
          .listen((line) => _logger.d('$name: $line'));
    }
  }

  Future<bool> _isApiPortOpen() async {
    try {
      final socket = await Socket.connect(
        apiHost,
        apiPort,
        timeout: const Duration(milliseconds: 200),
      );
      await socket.close();
      return true;
    } catch (_) {
      return false;
    }
  }

  // By absolute path, like the daemon's binaries: a `ps` put earlier in the
  // `PATH` would decide who gets the signal. On Windows the same for
  // PowerShell and taskkill, from the system folder.
  static const String _ps = '/bin/ps';
  static String get _system32 =>
      '${Platform.environment['SystemRoot'] ?? r'C:\Windows'}\\System32';

  // On Windows there is no `ps`: PowerShell gives the list, in the same
  // format (pid, space, command line), in UTF-8 so that a folder with
  // accented letters stays the same. Only amuled and amuleapi: nothing is
  // needed of the other processes. With `-Command` and in clear, not with
  // `-EncodedCommand`: an encoded command launched by an unsigned executable
  // is one of the signs Defender and antivirus software look for. Without
  // double quotes, which the command line would have to protect.
  static const String _windowsProcessListScript =
      r"$ErrorActionPreference = 'Stop'; "
      r'[Console]::OutputEncoding = [Text.Encoding]::UTF8; '
      r'Get-CimInstance Win32_Process | '
      r"Where-Object { $_.Name -in 'amuled.exe', 'amuleapi.exe' } | "
      r"ForEach-Object { [string]$_.ProcessId + ' ' + $_.CommandLine }";

  // The processes with their command lines, one line each; null if the list
  // cannot be read, and then nothing's ownership is proven.
  Future<String?> _processList() => readProcessList(
    () => Platform.isWindows
        ? Process.start('$_system32\\WindowsPowerShell\\v1.0\\powershell.exe', [
            '-NoProfile',
            '-NonInteractive',
            '-Command',
            _windowsProcessListScript,
          ])
        : Process.start(_ps, ['-ww', '-A', '-o', 'pid=,command=']),
    timeout: processListTimeout,
  );

  // The pid in `muleLock`, only if in the list [processes] it is still an
  // amuled on our folder.
  int? _ourDaemonPidIn(String processes, Directory amuleDir) {
    final lock = File('${amuleDir.path}${Platform.pathSeparator}muleLock');
    if (!lock.existsSync()) return null;
    final pid = pidFromMuleLock(lock.readAsStringSync());
    if (pid == null) return null;
    final command = commandLineOf(psOutput: processes, pid: pid);
    return command != null &&
            isOurDaemonCommand(
              commandLine: command,
              configDir: amuleDir.path,
              separator: Platform.pathSeparator,
            )
        ? pid
        : null;
  }

  // Whether [pid] is still our amuled; null if the list cannot be read:
  // neither ours nor gone, it is not known.
  Future<bool?> _isOurDaemonPid(int pid, Directory amuleDir) async {
    final processes = await _processList();
    return processes == null
        ? null
        : _ourDaemonPidIn(processes, amuleDir) == pid;
  }

  // Like [_isOurDaemonPid], for an amuleapi.
  Future<bool?> _isOurApiPid(int pid, Directory amuleDir) async {
    final processes = await _processList();
    if (processes == null) return null;
    final command = commandLineOf(psOutput: processes, pid: pid);
    return command != null &&
        isOurApiCommand(
          commandLine: command,
          configDir: amuleDir.path,
          separator: Platform.pathSeparator,
        );
  }

  // False also when the list cannot be read: an amuled not proven gone is
  // not gone, and the caller must not delete `muleLock` and start a second
  // one next to it.
  Future<bool> _terminateOurDaemon(
    Directory amuleDir, {
    Duration? killAfter,
  }) async {
    final processes = await _processList();
    if (processes == null) return false;
    final pid = _ourDaemonPidIn(processes, amuleDir);
    if (pid == null) return true;
    return _terminateIfStillOurs(
      pid,
      (candidate) => _isOurDaemonPid(candidate, amuleDir),
      killAfter: killAfter,
    );
  }

  // A single SIGTERM, then wait. The pid is proven ours again right before
  // the signal: between the decision and here the process may have exited,
  // and the pid passed to another one. [stillOurs] null (the list cannot be
  // read) is not a proof: before the signal nothing is sent, after it it
  // does not count as gone, and at the deadline it is reported as not gone.
  // With [killAfter] (a stuck amuled), if after that time it is still ours,
  // SIGKILL: never a second SIGTERM.
  Future<bool> _terminateIfStillOurs(
    int pid,
    Future<bool?> Function(int pid) stillOurs, {
    Duration? killAfter,
  }) async {
    final before = await stillOurs(pid);
    if (before == false) return true;
    if (before == null) return false;
    await _terminate(pid);
    if (killAfter != null) {
      if (await _goneWithin(pid, stillOurs, killAfter)) return true;
      if (await stillOurs(pid) != true) return false;
      await _terminate(pid, hard: true);
    }
    return _goneWithin(pid, stillOurs, _gracefulExitTimeout);
  }

  Future<bool> _goneWithin(
    int pid,
    Future<bool?> Function(int pid) stillOurs,
    Duration timeout,
  ) async {
    final deadline = _now().add(timeout);
    while (_now().isBefore(deadline)) {
      await Future<void>.delayed(const Duration(milliseconds: 250));
      if (await stillOurs(pid) == false) return true;
    }
    return false;
  }

  // On POSIX a SIGTERM, with which amuled saves and exits. On Windows there
  // is no graceful signal: `Process.killPid` would terminate only amuled and
  // leave amuleapi orphaned on the port. The whole tree is stopped with
  // taskkill, without the exit save. [hard] is for a stuck amuled, which
  // does not hear SIGTERM: SIGKILL (already so on Windows).
  Future<void> _terminate(int pid, {bool hard = false}) async {
    if (!Platform.isWindows) {
      Process.killPid(
        pid,
        hard ? ProcessSignal.sigkill : ProcessSignal.sigterm,
      );
      return;
    }
    await Process.run('$_system32\\taskkill.exe', ['/PID', '$pid', '/T', '/F']);
  }

  Future<bool> _acceptsLogin(String password) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 2);
    try {
      final request = await client.postUrl(
        Uri.http('$apiHost:$apiPort', '/api/v1/auth/login'),
      );
      request.headers.contentType = ContentType.json;
      request.write(jsonEncode({'password': password}));
      final response = await request.close().timeout(
        const Duration(seconds: 3),
      );
      await response.drain<void>();
      return response.statusCode == 200;
    } catch (_) {
      return false;
    } finally {
      client.close(force: true);
    }
  }

  ({File amuleapi, File amuled})? _locateDesktopBinaries() {
    final exeSuffix = Platform.isWindows ? '.exe' : '';
    final separator = Platform.pathSeparator;
    final executablePath = Platform.resolvedExecutable;
    final dirs = desktopBinaryDirs(
      executablePath: executablePath,
      separator: separator,
    );

    for (final dir in dirs) {
      final amuled = File('$dir${separator}amuled$exeSuffix');
      final amuleapi = File('$dir${separator}amuleapi$exeSuffix');
      if (amuled.existsSync() && amuleapi.existsSync()) {
        return (amuled: amuled, amuleapi: amuleapi);
      }
    }
    return null;
  }

  Directory _resolveDesktopConfigDir() {
    final home =
        Platform.environment['HOME'] ??
        Platform.environment['USERPROFILE'] ??
        Directory.systemTemp.path;
    final name = config.desktopConfigDirName;
    final basePath = switch (Platform.operatingSystem) {
      'macos' => '$home/Library/Application Support/$name/amule',
      'windows' => '${Platform.environment['APPDATA'] ?? home}\\$name\\amule',
      _ => '$home/.local/share/$name/amule',
    };
    return Directory(basePath)..createSync(recursive: true);
  }

  // The usual folder under Downloads, not created yet; null with copies off
  // or without a Downloads folder.
  String? _defaultExportDirPath() {
    final folderName = config.export?.folderName;
    if (folderName == null) return null;
    final environment = Platform.environment;
    return desktopExportDirPath(
      downloadsDirPath: desktopDownloadsDir(
        operatingSystem: Platform.operatingSystem,
        environment: environment,
        xdgUserDirs: Platform.isLinux ? _readXdgUserDirs(environment) : null,
      ),
      folderName: folderName,
      separator: Platform.pathSeparator,
    );
  }

  // The folders as they are expected to be, without looking at the copies'
  // folder: the person's choice (read from the engine's data), or the usual
  // one. To be shown on the first frame, not used
  // (`DesktopFolders.verified` false).
  DesktopFolders _expectedFolders(Directory amuleDir, String incomingDirPath) {
    final exportWanted = config.export != null;
    final defaultExportDirPath = _defaultExportDirPath();
    final chosenExportDirPath = exportWanted
        ? readDesktopChosenExportDir(amuleDir.path)
        : null;
    return DesktopFolders(
      dataDirPath: amuleDir.path,
      incomingDirPath: incomingDirPath,
      exportDirPath: chosenExportDirPath ?? defaultExportDirPath,
      exportWanted: exportWanted,
      defaultExportDirPath: defaultExportDirPath,
      chosenExportDirPath: chosenExportDirPath,
      verified: false,
    );
  }

  // The copies' folder: the one the person chose, if any, or the usual one,
  // created if missing. If neither (on macOS the person can deny the app
  // the Downloads folder) the files stay in `Incoming`, which the app shows
  // and calls a fallback (`SaveFolderKind.fallback`): an engine that does
  // not start would be worse. The next start tries again. Asynchronous and
  // with a timeout, without a write probe: see [resolveDesktopExportDir].
  Future<DesktopFolders> _verifyFolders(DesktopFolders expected) async =>
      DesktopFolders(
        dataDirPath: expected.dataDirPath,
        incomingDirPath: expected.incomingDirPath,
        exportDirPath: await resolveDesktopExportDir(
          chosenDirPath: expected.chosenExportDirPath,
          defaultDirPath: expected.defaultExportDirPath,
          dataDirPath: expected.dataDirPath,
          probe: false,
          logger: _logger,
        ),
        exportWanted: expected.exportWanted,
        defaultExportDirPath: expected.defaultExportDirPath,
        chosenExportDirPath: expected.chosenExportDirPath,
      );

  String? _readXdgUserDirs(Map<String, String> environment) {
    final path = xdgUserDirsPath(environment);
    if (path == null) return null;
    try {
      return File(path).readAsStringSync();
    } on FileSystemException {
      return null;
    }
  }

  File _stampFile(Directory amuleDir) =>
      File('${amuleDir.path}${Platform.pathSeparator}.last_bootstrap_sync');

  // Before the daemon: without them it would start not knowing whom to
  // connect to. An error here does not stop the start, which can succeed
  // with the files that are there.
  Future<void> _downloadMissingBootstrapFilesQuietly(Directory amuleDir) async {
    try {
      await _downloadMissingBootstrapFiles(amuleDir);
    } catch (error) {
      _logger.w('Downloading server.met/nodes.dat failed', error: error);
    }
  }

  Future<void> _downloadMissingBootstrapFiles(Directory amuleDir) async {
    final sep = Platform.pathSeparator;
    final targets = [
      (
        file: File('${amuleDir.path}${sep}server.met'),
        minBytes: serverMetMinBytes,
        urls: config.serverMetUrls,
        isValid: looksLikeServerMet,
      ),
      (
        file: File('${amuleDir.path}${sep}nodes.dat'),
        minBytes: nodesDatMinBytes,
        urls: config.nodesDatUrls,
        isValid: looksLikeNodesDat,
      ),
    ];
    // Only the missing ones: one that is there is already what amuled learned.
    final missing = targets
        .where(
          (target) => needsBootstrapDownload(
            exists: target.file.existsSync(),
            length: target.file.existsSync() ? target.file.lengthSync() : 0,
            minBytes: target.minBytes,
          ),
        )
        .toList();
    if (missing.isEmpty) return;

    final stampFile = _stampFile(amuleDir);
    final lastMs = stampFile.existsSync()
        ? int.tryParse(stampFile.readAsStringSync().trim())
        : null;
    if (!bootstrapDownloadDue(
      now: _now(),
      lastAttempt: lastMs == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(lastMs),
    )) {
      return;
    }
    // The attempt is recorded first: offline, the next start does not retry at
    // once.
    stampFile.writeAsStringSync('${_now().millisecondsSinceEpoch}');

    for (final target in missing) {
      for (final url in target.urls) {
        final bytes = await _downloadBytes(url);
        if (bytes != null && target.isValid(bytes)) {
          _writeAtomically(target.file, bytes);
          break;
        }
      }
    }
  }

  // Never a half-written file: a truncated one above the threshold would
  // never be downloaded again, and amuled would start with it.
  void _writeAtomically(File target, Uint8List bytes) {
    final partial = File('${target.path}.part')
      ..writeAsBytesSync(bytes, flush: true);
    partial.renameSync(target.path);
  }

  Future<Uint8List?> _downloadBytes(String url) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 3);
    try {
      final request = await client.getUrl(Uri.parse(url));
      request.headers.set(HttpHeaders.userAgentHeader, 'aMule/$amuleVersion');
      final response = await request.close().timeout(
        const Duration(seconds: 4),
      );
      if (response.statusCode < 200 || response.statusCode >= 300) {
        return null;
      }
      final builder = BytesBuilder(copy: false);
      await for (final chunk in response) {
        builder.add(chunk);
      }
      return builder.takeBytes();
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  void _writeOrUpdateConfig({
    required Directory amuleDir,
    required Directory tempDir,
    required Directory incomingDir,
    required File amuleapiBin,
    required String ecPasswordDigest,
  }) {
    final confFile = File(
      '${amuleDir.path}${Platform.pathSeparator}amule.conf',
    );
    if (confFile.existsSync()) {
      final current = confFile.readAsStringSync();
      final updated = withPorts(
        withIncomingDir(
          withAmuleapiPath(
            withApiBindAddress(withEcCredentials(current, ecPasswordDigest)),
            amuleapiBin.path,
          ),
          incomingDir.path,
        ),
        tcpPort: config.tcpPort,
        udpPort: config.udpPort,
        ecPort: config.ecPort,
        apiPort: apiPort,
      );
      if (updated != current) confFile.writeAsStringSync(updated);
      return;
    }
    confFile.writeAsStringSync(
      initialDesktopAmuleConf(
        tempDirPath: tempDir.path,
        incomingDirPath: incomingDir.path,
        amuleapiPath: amuleapiBin.path,
        apiHost: apiHost,
        apiPort: apiPort,
        ecPort: config.ecPort,
        tcpPort: config.tcpPort,
        udpPort: config.udpPort,
        ecPasswordDigest: ecPasswordDigest,
      ),
    );
  }

  /// If it fails it throws, and the daemon does not start: started anyway, it
  /// would refuse every login, and after 5 errors `amuleapi` blocks the address
  /// for 5 minutes.
  Future<void> _ensureAdminPassword({
    required Directory amuleDir,
    required File amuleapiBin,
    required EngineSecrets secrets,
    required bool force,
  }) async {
    final passwordsFile = File(
      '${amuleDir.path}${Platform.pathSeparator}amuleapi-passwords',
    );
    if (!force &&
        !adminPasswordNeedsApplying(
          passwordsFileHasContent:
              passwordsFile.existsSync() && passwordsFile.lengthSync() > 0,
          apiApplied: secrets.apiApplied,
        )) {
      return;
    }
    final process = await Process.start(
      amuleapiBin.path,
      ['--config-dir=${amuleDir.path}', '--set-admin-pass-stdin'],
      workingDirectory: amuleDir.path,
      environment: {'HOME': amuleDir.path},
    );
    _drain(process, 'amuleapi');
    process.stdin.writeln(secrets.apiPassword);
    await process.stdin.close();
    // With a limit, like the other waits on a process in this file: a stuck
    // `amuleapi` would hold the start forever, with no error in the log.
    // Once it expires, it is killed and the start fails.
    final code = await process.exitCode.timeout(
      _adminPasswordTimeout,
      onTimeout: () {
        process.kill(ProcessSignal.sigkill);
        throw TimeoutException(
          'amuleapi --set-admin-pass-stdin did not exit',
          _adminPasswordTimeout,
        );
      },
    );
    if (code != 0) {
      throw StateError('amuleapi --set-admin-pass-stdin exited with $code');
    }
    await _secrets.markApiApplied();
  }
}
