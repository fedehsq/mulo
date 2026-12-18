import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:amule_engine/src/models/engine_lifecycle.dart';
import 'package:amule_engine/src/models/save_folder.dart';
import 'package:amule_engine/src/services/desktop_daemon_service.dart';
import 'package:flutter_test/flutter_test.dart';

Uint8List _bytes(int length, void Function(ByteData data) fill) {
  final data = ByteData(length);
  fill(data);
  return data.buffer.asUint8List();
}

void main() {
  group('server.met and nodes.dat', () {
    final now = DateTime(2026, 11, 11, 12);

    test('are downloaded only if missing or too small', () {
      // Before, they were downloaded again every 6 hours over the ones amuled
      // had rewritten on exit, throwing away what it had learned.
      expect(
        needsBootstrapDownload(exists: false, length: 0, minBytes: 32),
        isTrue,
      );
      expect(
        needsBootstrapDownload(exists: true, length: 32, minBytes: 32),
        isTrue,
      );
      expect(
        needsBootstrapDownload(exists: true, length: 33, minBytes: 32),
        isFalse,
      );
    });

    test('never attempted: try', () {
      expect(bootstrapDownloadDue(now: now, lastAttempt: null), isTrue);
    });

    test('offline, a recent failed attempt is not repeated at every start', () {
      // Before, only a successful download counted: offline every start redid
      // three failed downloads, some twenty seconds before the daemon.
      expect(
        bootstrapDownloadDue(
          now: now,
          lastAttempt: now.subtract(const Duration(minutes: 5)),
        ),
        isFalse,
      );
      expect(
        bootstrapDownloadDue(
          now: now,
          lastAttempt: now.subtract(bootstrapRetryInterval),
        ),
        isTrue,
      );
    });

    test('an attempt in the future blocks nothing', () {
      expect(
        bootstrapDownloadDue(
          now: now,
          lastAttempt: now.add(const Duration(days: 1)),
        ),
        isTrue,
      );
    });
  });

  group('shape check', () {
    test('server.met: plausible header and server count', () {
      Uint8List serverMet(int header, int count) => _bytes(64, (data) {
        data.setUint8(0, header);
        data.setInt32(1, count, Endian.little);
      });

      expect(looksLikeServerMet(serverMet(0x0E, 12)), isTrue);
      expect(looksLikeServerMet(serverMet(0xE0, 12)), isTrue);
      expect(looksLikeServerMet(serverMet(0x3C, 12)), isFalse); // HTML's '<'
      expect(looksLikeServerMet(serverMet(0x0E, 0)), isFalse);
      expect(looksLikeServerMet(serverMet(0x0E, 5000)), isFalse);
      expect(looksLikeServerMet(Uint8List(16)..[0] = 0x0E), isFalse);
    });

    test('nodes.dat: versioned or old format', () {
      Uint8List nodesDat(int legacy, int version, int contacts) =>
          _bytes(128, (data) {
            data.setInt32(0, legacy, Endian.little);
            data.setInt32(4, version, Endian.little);
            data.setInt32(8, contacts, Endian.little);
          });

      expect(looksLikeNodesDat(nodesDat(0, 2, 200)), isTrue);
      expect(looksLikeNodesDat(nodesDat(50, 0, 0)), isTrue);
      expect(looksLikeNodesDat(nodesDat(0, 4, 200)), isFalse);
      expect(looksLikeNodesDat(nodesDat(0, 2, 0)), isFalse);
      expect(looksLikeNodesDat(nodesDat(0, 0, 0)), isFalse);
      expect(looksLikeNodesDat(Uint8List(32)), isFalse);
    });
  });

  group('where the binaries are looked for', () {
    const exe = '/Applications/Engine.app/Contents/MacOS/Engine';

    test('only next to the app, never the PATH nor the current folder', () {
      expect(desktopBinaryDirs(executablePath: exe, separator: '/'), [
        '/Applications/Engine.app/Contents/MacOS',
        '/Applications/Engine.app/Contents/MacOS/bin',
        '/Applications/Engine.app/Contents/Resources/bin',
      ]);
    });
  });

  group('amule.conf', () {
    test('the install\'s digest replaces the fixed one', () {
      const old =
          '[ExternalConnect]\n'
          'AcceptExternalConnections=1\n'
          'ECAddress=0.0.0.0\n'
          'ECPort=4712\n'
          'ECPassword=63a9f0ea7bb98050796b649e85481845\n';
      const digest = '0123456789abcdef0123456789abcdef';

      final updated = withEcCredentials(old, digest);

      expect(updated, contains('ECPassword=$digest\n'));
      expect(updated, isNot(contains('63a9f0ea')));
      expect(updated, contains('ECAddress=127.0.0.1\n'));
    });

    test('without ECPassword it adds it under [ExternalConnect]', () {
      const digest = '0123456789abcdef0123456789abcdef';

      expect(
        withEcCredentials('[ExternalConnect]\nECPort=4712\n', digest),
        '[ExternalConnect]\n'
        'ECPassword=$digest\n'
        'ECAddress=127.0.0.1\n'
        'ECPort=4712\n',
      );
    });

    test('a CRLF conf without ECPassword gets it, and stays CRLF', () {
      // wxFileConfig's file on Windows: the line was inserted after a literal
      // '[ExternalConnect]\n', which is not here, and amuled started with no
      // EC password.
      const digest = '0123456789abcdef0123456789abcdef';

      expect(
        withEcCredentials(
          '[ExternalConnect]\r\nECAddress=0.0.0.0\r\nECPort=4712\r\n',
          digest,
        ),
        '[ExternalConnect]\r\n'
        'ECPassword=$digest\r\n'
        'ECAddress=127.0.0.1\r\n'
        'ECPort=4712\r\n',
      );
    });

    test(
      'ECPassword and ECAddress outside [ExternalConnect] are left alone',
      () {
        const digest = '0123456789abcdef0123456789abcdef';

        expect(
          withEcCredentials(
            '[Other]\nECPassword=x\nECAddress=y\n'
            '[ExternalConnect]\nECPassword=old\nECAddress=0.0.0.0\n',
            digest,
          ),
          '[Other]\nECPassword=x\nECAddress=y\n'
          '[ExternalConnect]\nECPassword=$digest\nECAddress=127.0.0.1\n',
        );
      },
    );

    test('the amuleapi path follows the bundle, only under [AmuleApi]', () {
      // The bundle moved: the conf written at the first start still points to
      // the old bundle, and amuled would start that amuleapi.
      const old =
          '[eMule]\n'
          'Path=/not/mine\n'
          '[AmuleApi]\n'
          'Enabled=1\n'
          'Path=/Old/Engine.app/Contents/Resources/bin/amuleapi\n'
          '[Other]\n'
          'Path=/nor/this\n';

      expect(
        withAmuleapiPath(
          old,
          '/New/Engine.app/Contents/Resources/bin/amuleapi',
        ),
        '[eMule]\n'
        'Path=/not/mine\n'
        '[AmuleApi]\n'
        'Enabled=1\n'
        'Path=/New/Engine.app/Contents/Resources/bin/amuleapi\n'
        '[Other]\n'
        'Path=/nor/this\n',
      );
    });

    test('without Path under [AmuleApi] it adds it there', () {
      expect(
        withAmuleapiPath(
          '[AmuleApi]\nEnabled=1\n[Other]\nPath=/x\n',
          '/b/amuleapi',
        ),
        '[AmuleApi]\nPath=/b/amuleapi\nEnabled=1\n[Other]\nPath=/x\n',
      );
    });

    test('without [AmuleApi] the file stays as it is', () {
      const conf = '[eMule]\nPath=/x\n';

      expect(withAmuleapiPath(conf, '/b/amuleapi'), conf);
    });

    test('a CRLF conf stays CRLF', () {
      expect(
        withAmuleapiPath('[AmuleApi]\r\nPath=/old\r\n', r'C:\b\amuleapi.exe'),
        // The backslashes doubled: see the `amuleConfPath` test.
        '[AmuleApi]\r\nPath=C:\\\\b\\\\amuleapi.exe\r\n',
      );
    });

    test('BindAddress goes back to the loopback, only under [AmuleApi]', () {
      // A conf changed by hand put amuleapi on 0.0.0.0: the password was left
      // as the only defence.
      expect(
        withApiBindAddress(
          '[WebServer]\n'
          'BindAddress=0.0.0.0\n'
          '[AmuleApi]\n'
          'Enabled=1\n'
          'BindAddress=0.0.0.0\n',
        ),
        '[WebServer]\n'
        'BindAddress=0.0.0.0\n'
        '[AmuleApi]\n'
        'Enabled=1\n'
        'BindAddress=127.0.0.1\n',
      );
    });

    test('without BindAddress under [AmuleApi] it adds it there', () {
      expect(
        withApiBindAddress('[AmuleApi]\nEnabled=1\n[Other]\nX=1\n'),
        '[AmuleApi]\nBindAddress=127.0.0.1\nEnabled=1\n[Other]\nX=1\n',
      );
    });

    test('BindAddress in a CRLF conf stays CRLF', () {
      expect(
        withApiBindAddress('[AmuleApi]\r\nBindAddress=0.0.0.0\r\n'),
        '[AmuleApi]\r\nBindAddress=127.0.0.1\r\n',
      );
    });

    test('the finished files\' folder is rewritten, only under [eMule]', () {
      // A conf written when amuled wrote into the person's folder under
      // Downloads, and also shared what they put there: it goes back to
      // Incoming in the data folder.
      const old =
          '[eMule]\n'
          'TempDir=/data/Temp\n'
          'IncomingDir=/Users/x/Downloads/App\n'
          '[Other]\n'
          'IncomingDir=/not/mine\n';

      expect(
        withIncomingDir(old, '/data/Incoming'),
        '[eMule]\n'
        'TempDir=/data/Temp\n'
        'IncomingDir=/data/Incoming\n'
        '[Other]\n'
        'IncomingDir=/not/mine\n',
      );
      expect(
        withIncomingDir('[eMule]\r\nPort=4662\r\n', r'C:\data\Incoming'),
        '[eMule]\r\nIncomingDir=C:\\\\data\\\\Incoming\r\nPort=4662\r\n',
      );
    });

    test('a Windows path reaches amuled with its backslashes', () {
      // wxFileConfig reads `\` as an escape: written plain, amuled read
      // `C:sers...ncoming`, did not create the folder and did not find
      // amuleapi (tried on the PC on 2026-11-15). Doubled, it reads the path.
      expect(
        amuleConfPath(r'C:\Users\nina\Incoming'),
        r'C:\\Users\\nina\\Incoming',
      );
      expect(amuleConfPath('/data/Incoming'), '/data/Incoming');
      final conf = initialDesktopAmuleConf(
        tempDirPath: r'C:\d\Temp',
        incomingDirPath: r'C:\d\Incoming',
        amuleapiPath: r'C:\app\bin\amuleapi.exe',
        apiHost: '127.0.0.1',
        apiPort: 4713,
        ecPort: 4712,
        tcpPort: 4662,
        udpPort: 4672,
        ecPasswordDigest: '0123456789abcdef0123456789abcdef',
      );
      expect(
        conf,
        contains(
          r'TempDir=C:\\d\\Temp'
          '\n',
        ),
      );
      expect(
        conf,
        contains(
          r'IncomingDir=C:\\d\\Incoming'
          '\n',
        ),
      );
      expect(
        conf,
        contains(
          r'Path=C:\\app\\bin\\amuleapi.exe'
          '\n',
        ),
      );
      // And it reads back as it was, for an adopted amuled.
      expect(incomingDirOf(conf), r'C:\d\Incoming');
    });

    test('the ports are rewritten, each only in its own section', () {
      // A conf written with the old ports: without rewriting it amuleapi
      // stayed on the old one, and the app called it on the new one.
      const old =
          '[eMule]\n'
          'Port=4662\n'
          'UDPPort=4672\n'
          '[ExternalConnect]\n'
          'ECPort=4712\n'
          '[AmuleApi]\n'
          'HttpPort=4713\n'
          '[Other]\n'
          'Port=1\n'
          'ECPort=2\n'
          'HttpPort=3\n';

      expect(
        withPorts(
          old,
          tcpPort: 5662,
          udpPort: 5672,
          ecPort: 5712,
          apiPort: 5713,
        ),
        '[eMule]\n'
        'Port=5662\n'
        'UDPPort=5672\n'
        '[ExternalConnect]\n'
        'ECPort=5712\n'
        '[AmuleApi]\n'
        'HttpPort=5713\n'
        '[Other]\n'
        'Port=1\n'
        'ECPort=2\n'
        'HttpPort=3\n',
      );
    });

    test('a missing port is added at the top of its section', () {
      expect(
        withPorts(
          '[eMule]\nNick=x\n[AmuleApi]\nEnabled=1\n',
          tcpPort: 5662,
          udpPort: 5672,
          ecPort: 5712,
          apiPort: 5713,
        ),
        // Without [ExternalConnect] ECPort is not added.
        '[eMule]\nUDPPort=5672\nPort=5662\nNick=x\n'
        '[AmuleApi]\nHttpPort=5713\nEnabled=1\n',
      );
    });

    test('the first amule.conf carries the digest and not the fixed one', () {
      const digest = 'fedcba9876543210fedcba9876543210';
      final conf = initialDesktopAmuleConf(
        tempDirPath: '/t',
        incomingDirPath: '/i',
        amuleapiPath: '/b/amuleapi',
        apiHost: '127.0.0.1',
        apiPort: 4713,
        ecPort: 4712,
        tcpPort: 4662,
        udpPort: 4672,
        ecPasswordDigest: digest,
      );

      expect(conf, contains('ECPassword=$digest\n'));
    });

    String initialConf() => initialDesktopAmuleConf(
      tempDirPath: '/t',
      incomingDirPath: '/i',
      amuleapiPath: '/b/amuleapi',
      apiHost: '127.0.0.1',
      apiPort: 4713,
      ecPort: 4712,
      tcpPort: 4662,
      udpPort: 4672,
      ecPasswordDigest: '0123456789abcdef0123456789abcdef',
    );

    test('the first amule.conf carries the configuration\'s ports', () {
      final conf = initialDesktopAmuleConf(
        tempDirPath: '/t',
        incomingDirPath: '/i',
        amuleapiPath: '/b/amuleapi',
        apiHost: '127.0.0.1',
        apiPort: 5713,
        ecPort: 5712,
        tcpPort: 5662,
        udpPort: 5672,
        ecPasswordDigest: '0123456789abcdef0123456789abcdef',
      );

      expect(conf, contains('Port=5662\nUDPPort=5672\n'));
      expect(conf, contains('ECPort=5712\n'));
      expect(conf, contains('HttpPort=5713\n'));
    });

    test('the first amule.conf asks for the first and last part first', () {
      // The preview starts from the head and from the trailing index.
      expect(initialConf(), contains('\nPreviewPrio=1\n'));
    });

    test('the first amule.conf uses the keys amuled reads', () {
      final conf = initialConf();

      expect(conf, contains('[eMule]\n'));
      expect(conf, contains('ICH=1\n'));
      expect(
        conf,
        contains(
          '[Obfuscation]\n'
          'IsClientCryptLayerSupported=1\n'
          'IsCryptLayerRequested=1\n'
          'IsClientCryptLayerRequired=0\n',
        ),
      );
      for (final dead in [
        'ICHEnabled',
        'IsClientCryptLayerRequested',
        'IsServerCryptLayerTCPRequested',
        'IsServerCryptLayerUDPRequested',
      ]) {
        expect(conf, isNot(contains('$dead=')), reason: dead);
      }
      // On the desktop amuled's UPnP is the only port mapper.
      expect(conf, contains('UPnPEnabled=1\n'));
    });

    test('the minimum free space is in MiB, not one mega', () {
      expect(
        initialConf(),
        contains('MinFreeDiskSpace=$minFreeDiskSpaceMib\n'),
      );
      expect(minFreeDiskSpaceMib, 5120);
    });

    test('a password already written but not ours is applied again', () {
      expect(
        adminPasswordNeedsApplying(
          passwordsFileHasContent: true,
          apiApplied: false,
        ),
        isTrue,
      );
      expect(
        adminPasswordNeedsApplying(
          passwordsFileHasContent: false,
          apiApplied: true,
        ),
        isTrue,
      );
      expect(
        adminPasswordNeedsApplying(
          passwordsFileHasContent: true,
          apiApplied: true,
        ),
        isFalse,
      );
    });
  });

  group('the finished files\' folder', () {
    test('macOS and Windows: the person\'s Downloads folder', () {
      expect(
        desktopDownloadsDir(
          operatingSystem: 'macos',
          environment: {'HOME': '/Users/x'},
        ),
        '/Users/x/Downloads',
      );
      expect(
        desktopDownloadsDir(
          operatingSystem: 'windows',
          environment: {'USERPROFILE': r'C:\Users\x', 'HOME': '/ignorata'},
        ),
        r'C:\Users\x\Downloads',
      );
    });

    test('Linux: XDG_DOWNLOAD_DIR, with \$HOME or absolute', () {
      String? linux(String? dirs) => desktopDownloadsDir(
        operatingSystem: 'linux',
        environment: {'HOME': '/home/x'},
        xdgUserDirs: dirs,
      );

      expect(
        linux(
          'XDG_DESKTOP_DIR="\$HOME/Scrivania"\n'
          'XDG_DOWNLOAD_DIR="\$HOME/Scaricati"\n',
        ),
        '/home/x/Scaricati',
      );
      expect(linux('XDG_DOWNLOAD_DIR="/mnt/data/"\n'), '/mnt/data');
      expect(linux(null), '/home/x/Downloads');
      // The home itself is «folder disabled»: the files are not scattered there.
      expect(linux('XDG_DOWNLOAD_DIR="\$HOME/"\n'), '/home/x/Downloads');
      expect(linux('XDG_DOWNLOAD_DIR="relativa"\n'), '/home/x/Downloads');
    });

    test('Linux: user-dirs.dirs edited by hand, read as the shell does', () {
      String? linux(String dirs) => desktopDownloadsDir(
        operatingSystem: 'linux',
        environment: {'HOME': '/home/x'},
        xdgUserDirs: dirs,
      );

      // Indented, unquoted, with a trailing comment.
      expect(
        linux('  XDG_DOWNLOAD_DIR=\$HOME/Scaricati # mine\n'),
        '/home/x/Scaricati',
      );
      expect(
        linux('XDG_DOWNLOAD_DIR="\$HOME/My files" # mine\r\n'),
        '/home/x/My files',
      );
      // `\"` and `\$` are characters of the name: the escaped `$HOME` is not expanded.
      expect(
        linux(r'XDG_DOWNLOAD_DIR="/data/\"film\"/\$HOME"'),
        r'/data/"film"/$HOME',
      );
      expect(linux(r'XDG_DOWNLOAD_DIR="\$HOME/x"'), '/home/x/Downloads');
      // Comments do not count, and the last line wins, as in the shell.
      expect(
        linux(
          '# XDG_DOWNLOAD_DIR="/vecchia"\n'
          'XDG_DOWNLOAD_DIR="/prima"\n'
          'XDG_DOWNLOAD_DIR="/dopo"\n',
        ),
        '/dopo',
      );
      // A quote never closed: the shell does not read it, and neither do we.
      expect(linux('XDG_DOWNLOAD_DIR="/rotta\n'), '/home/x/Downloads');
    });

    test('Linux: an empty XDG_CONFIG_HOME counts as absent', () {
      expect(
        xdgUserDirsPath({'HOME': '/home/x', 'XDG_CONFIG_HOME': ''}),
        '/home/x/.config/user-dirs.dirs',
      );
      expect(
        xdgUserDirsPath({'HOME': '/home/x', 'XDG_CONFIG_HOME': 'rel'}),
        '/home/x/.config/user-dirs.dirs',
      );
      expect(
        xdgUserDirsPath({'HOME': '/home/x', 'XDG_CONFIG_HOME': '/cfg'}),
        '/cfg/user-dirs.dirs',
      );
      expect(xdgUserDirsPath({}), isNull);
    });

    test('without a home nothing is made up', () {
      expect(
        desktopDownloadsDir(operatingSystem: 'macos', environment: {}),
        isNull,
      );
      expect(
        desktopDownloadsDir(operatingSystem: 'windows', environment: {}),
        isNull,
      );
    });

    test(
      'amuled writes into Incoming in the data folder, the copies under Downloads',
      () {
        // Never IncomingDir in the person's folder: amuled shares all of it,
        // even what they put there by hand.
        expect(
          desktopIncomingDirPath(configDirPath: '/data', separator: '/'),
          '/data/Incoming',
        );
        expect(
          desktopExportDirPath(
            downloadsDirPath: '/Users/x/Downloads',
            folderName: 'App',
            separator: '/',
          ),
          '/Users/x/Downloads/App',
        );
        // Copies off in the configuration: no copies' folder.
        expect(
          desktopExportDirPath(
            downloadsDirPath: '/Users/x/Downloads',
            folderName: null,
            separator: '/',
          ),
          isNull,
        );
        expect(
          desktopExportDirPath(
            downloadsDirPath: null,
            folderName: 'App',
            separator: '/',
          ),
          isNull,
        );
      },
    );
  });

  group('copying a finished file', () {
    // A record with a list inside is not compared by value.
    List<List<String>?> commands(String os) => [
      for (final command in desktopCopyCommands(
        operatingSystem: os,
        sourcePath: '/data/Incoming/a b.mkv',
        targetPath: '/d/App/a b.mkv',
      ))
        command == null ? null : [command.executable, ...command.arguments],
    ];

    test('a clone where the disk allows it, never a link', () {
      // macOS: the APFS clone, then Dart's copy if `cp` failed.
      expect(commands('macos'), [
        ['/bin/cp', '-c', '/data/Incoming/a b.mkv', '/d/App/a b.mkv'],
        null,
      ]);
      // Linux: a reflink where available, otherwise `cp` copies by itself;
      // Dart's copy for a `cp` that is missing or does not know the option
      // (busybox).
      expect(commands('linux'), [
        [
          '/bin/cp',
          '--reflink=auto',
          '/data/Incoming/a b.mkv',
          '/d/App/a b.mkv',
        ],
        null,
      ]);
      expect(commands('windows'), [null]);
      expect(commands('fuchsia'), [null]);
    });

    test('the copy on the host is a file of its own, not a link', () async {
      final dir = Directory.systemTemp.createTempSync('copia');
      addTearDown(() => dir.deleteSync(recursive: true));
      final source = File('${dir.path}/a b.mkv')..writeAsStringSync('data');
      final target = '${dir.path}/copia.mkv';

      expect(await copyDesktopFile(source.path, target), isTrue);
      expect(File(target).readAsStringSync(), 'data');
      expect(
        FileSystemEntity.isLinkSync(target),
        isFalse,
        reason: 'a symbolic link is not a copy',
      );
      // Changing the copy does not change the file the engine shares.
      File(target).writeAsStringSync('other');
      expect(source.readAsStringSync(), 'data');
      expect(
        await copyDesktopFile('${dir.path}/missing.mkv', '${dir.path}/x'),
        isFalse,
      );
    });
  });

  test(
    'a copy interrupted by the app quitting does not go on, and does not '
    'try another one',
    () async {
      final dir = Directory.systemTemp.createTempSync('copia');
      addTearDown(() => dir.deleteSync(recursive: true));
      // `cp` from a FIFO with no writer stays stuck, as on a file of GBs.
      final source = '${dir.path}/lento';
      Process.runSync('mkfifo', [source]);
      final abandon = Completer<void>();

      final copied = copyDesktopFile(
        source,
        '${dir.path}/copia',
        abandon: abandon.future,
      );
      await Future<void>.delayed(const Duration(milliseconds: 200));
      abandon.complete();

      // Returning is the proof already: Dart's copy from the same FIFO would
      // stay stuck forever.
      expect(await copied, isFalse);
    },
    timeout: const Timeout(Duration(seconds: 10)),
    skip: Platform.isWindows ? 'mkfifo does not exist' : false,
  );

  test('marking a file as downloaded: only on macOS, with no app name', () {
    final command = desktopQuarantineCommand(
      operatingSystem: 'macos',
      filePath: '/d/App/a b.zip',
      now: DateTime.fromMillisecondsSinceEpoch(0x6af8c684 * 1000),
    );
    expect(command?.executable, '/usr/bin/xattr');
    expect(command?.arguments, [
      '-w',
      'com.apple.quarantine',
      // Like Chrome: 0081, the time in hex; agent and id empty.
      '0081;6af8c684;;',
      '/d/App/a b.zip',
    ]);
    for (final os in ['linux', 'windows']) {
      expect(
        desktopQuarantineCommand(
          operatingSystem: os,
          filePath: '/a',
          now: DateTime(2026),
        ),
        isNull,
        reason: os,
      );
    }
  });

  test('on a macOS host the file is really marked', () async {
    final dir = Directory.systemTemp.createTempSync('quarantena');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File('${dir.path}/a.zip')..writeAsStringSync('zip');

    expect(await quarantineDesktopFile(file.path), isTrue);
    final read = Process.runSync('/usr/bin/xattr', [
      '-p',
      'com.apple.quarantine',
      file.path,
    ]);
    expect((read.stdout as String).trim(), startsWith('0081;'));
  }, skip: Platform.isMacOS ? false : 'only macOS has the quarantine');

  test(
    'the quarantine is removed only from the macOS bundle\'s bin/ and libs/',
    () {
      const bin = '/Applications/A.app/Contents/Resources/bin';
      final command = desktopEngineUnquarantineCommand(
        operatingSystem: 'macos',
        binaryDir: bin,
        separator: '/',
      );
      expect(command?.executable, '/usr/bin/xattr');
      expect(command?.arguments, [
        // Only that attribute, never `-c`; links touched as links.
        '-d', '-r', '-s', 'com.apple.quarantine',
        bin,
        '/Applications/A.app/Contents/Resources/libs',
      ]);
      // Outside the bundle, or anywhere but macOS: nothing.
      for (final (os, dir) in [
        ('macos', '/Applications/A.app/Contents/MacOS'),
        ('macos', '/Applications/A.app/Contents/MacOS/bin'),
        ('macos', '/Users/me/bin'),
        ('linux', '/opt/a/Contents/Resources/bin'),
        ('windows', r'C:\A\bin'),
      ]) {
        expect(
          desktopEngineUnquarantineCommand(
            operatingSystem: os,
            binaryDir: dir,
            separator: os == 'windows' ? r'\' : '/',
          ),
          isNull,
          reason: '$os $dir',
        );
      }
    },
  );

  test('on a macOS host the quarantine goes, and only it; the second time '
      'is not an error', () async {
    final root = Directory.systemTemp.createTempSync('bundle');
    addTearDown(() => root.deleteSync(recursive: true));
    final bin = Directory('${root.path}/A.app/Contents/Resources/bin')
      ..createSync(recursive: true);
    final libs = Directory('${root.path}/A.app/Contents/Resources/libs')
      ..createSync();
    final outside = File('${root.path}/outside')..writeAsStringSync('x');
    final files = [
      File('${bin.path}/amuled')..writeAsStringSync('x'),
      File('${libs.path}/libz.dylib')..writeAsStringSync('x'),
      outside,
    ];
    for (final file in files) {
      Process.runSync('/usr/bin/xattr', [
        '-w',
        'com.apple.quarantine',
        '0081;1;;',
        file.path,
      ]);
      Process.runSync('/usr/bin/xattr', ['-w', 'other', 'stays', file.path]);
    }

    expect(await unquarantineDesktopEngine(bin.path), isTrue);
    expect(await unquarantineDesktopEngine(bin.path), isTrue);
    String attributes(File file) =>
        Process.runSync('/usr/bin/xattr', [file.path]).stdout as String;
    for (final file in files.take(2)) {
      expect(attributes(file), isNot(contains('com.apple.quarantine')));
      expect(attributes(file), contains('other'));
    }
    expect(attributes(outside), contains('com.apple.quarantine'));
  }, skip: Platform.isMacOS ? false : 'only macOS has the quarantine');

  group('opening a finished file', () {
    test('each desktop\'s command, to open and to reveal', () {
      // A record with a list inside is not compared by value: it is reduced
      // to a list of strings.
      List<Object>? command(String os, DesktopFileAction action) {
        final found = desktopFileCommand(
          operatingSystem: os,
          action: action,
          filePath: '/d/Copies/a b.mkv',
          folderPath: '/d/Copies',
        );
        if (found == null) return null;
        return [found.executable, ...found.arguments, found.trustExitCode];
      }

      expect(command('macos', DesktopFileAction.open), [
        'open',
        '/d/Copies/a b.mkv',
        true,
      ]);
      expect(command('macos', DesktopFileAction.reveal), [
        'open',
        '-R',
        '/d/Copies/a b.mkv',
        true,
      ]);
      expect(command('linux', DesktopFileAction.open), [
        'xdg-open',
        '/d/Copies/a b.mkv',
        true,
      ]);
      // Linux has no common way to select the file: the folder.
      expect(command('linux', DesktopFileAction.reveal), [
        'xdg-open',
        '/d/Copies',
        true,
      ]);
      // `explorer` exits with 1 even when it opened.
      expect(command('windows', DesktopFileAction.open), [
        'explorer',
        '/d/Copies/a b.mkv',
        false,
      ]);
      expect(command('windows', DesktopFileAction.reveal), [
        'explorer',
        '/select,/d/Copies/a b.mkv',
        false,
      ]);
      expect(command('android', DesktopFileAction.open), isNull);
    });

    test('the path stays in the finished files\' folder', () {
      String? path(String name) => desktopFinishedFilePath(
        folderPath: '/d/Copies',
        fileName: name,
        separator: '/',
      );

      expect(path('film.mkv'), '/d/Copies/film.mkv');
      expect(path('..film.mkv'), '/d/Copies/..film.mkv');
      for (final name in ['', '.', '..', '../x', 'a/b', r'..\x']) {
        expect(path(name), isNull, reason: name);
      }
    });

    test('a program or a page does not open with a tap', () {
      for (final name in [
        'film.exe',
        'Film.EXE',
        'film.exe. .',
        'film.app',
        'film.command',
        'film.pkg',
        'film.sh',
        'film.AppImage',
        'film.desktop',
        'film.apk',
        'film.html',
        'film.svg',
      ]) {
        expect(desktopCanOpenFile(name), isFalse, reason: name);
      }
      for (final name in [
        'film.mkv',
        'disco.mp3',
        'libro.pdf',
        'senza',
        'a.zip',
      ]) {
        expect(desktopCanOpenFile(name), isTrue, reason: name);
      }
    });
  });

  group('the folder shown', () {
    SaveFolder shown({String? export, bool wanted = true}) => desktopSaveFolder(
      incomingDirPath: '/data/Incoming',
      exportDirPath: export,
      exportWanted: wanted,
    );

    test('the copies\' folder: the real path, nothing to warn about', () {
      final folder = shown(export: '/Users/x/Downloads/App');
      expect(folder.kind, SaveFolderKind.downloads);
      expect(folder.path, '/Users/x/Downloads/App');
      expect(folder.canChoose, isFalse);
    });

    test('copies wanted but no folder: Incoming, and it is the fallback', () {
      final folder = shown();
      expect(folder.kind, SaveFolderKind.fallback);
      expect(folder.path, '/data/Incoming');
    });

    test('the person\'s folder: chosen, or lost and said so', () {
      SaveFolder chosen(String? export) => desktopSaveFolder(
        incomingDirPath: '/data/Incoming',
        exportDirPath: export,
        exportWanted: true,
        chosenDirPath: '/Volumes/Disco/Film/',
        canChoose: true,
      );

      final reached = chosen('/Volumes/Disco/Film/');
      expect(reached.kind, SaveFolderKind.chosen);
      expect(reached.name, 'Film');
      expect(reached.path, '/Volumes/Disco/Film/');
      expect(reached.canChoose, isTrue);

      final lost = chosen('/Users/x/Downloads/App');
      expect(lost.kind, SaveFolderKind.unavailable);
      expect(lost.name, 'Film');
      expect(lost.path, '/Users/x/Downloads/App');

      expect(chosen(null).kind, SaveFolderKind.fallback);
    });

    test('with copies off there is nothing to choose', () {
      final folder = desktopSaveFolder(
        incomingDirPath: '/data/Incoming',
        exportDirPath: null,
        exportWanted: false,
        canChoose: true,
      );
      expect(folder.canChoose, isFalse);
    });

    test('Incoming with copies off is the choice, not a fallback', () {
      final folder = shown(wanted: false);
      expect(folder.kind, SaveFolderKind.downloads);
      expect(folder.path, '/data/Incoming');
    });

    test('a daemon already running writes where its amule.conf said', () {
      expect(
        incomingDirOf(
          '[AmuleApi]\nIncomingDir=/no\n[eMule]\nTempDir=/t\n'
          'IncomingDir=/data/Incoming\r\n',
        ),
        '/data/Incoming',
      );
      expect(incomingDirOf('[eMule]\nTempDir=/t\n'), isNull);
    });
  });

  group('an engine that does not start is reported', () {
    test(
      'someone else\'s port or an ownerless lock: they keep it from starting',
      () {
        // Before, the desktop phase was always «running»: with the port taken
        // by another process the app waited for an engine that was not there.
        // The port has a failure of its own: whoever holds it can be closed,
        // and the text says so.
        expect(
          desktopStartFailure(DesktopStartAction.leaveAlone),
          EngineFailure.portInUse,
        );
        // The lock has its own too: «close and reopen» does not remove it, it
        // must be deleted by hand.
        expect(
          desktopStartFailure(DesktopStartAction.lockNotProvable),
          EngineFailure.staleLock,
        );
      },
    );

    test('when it goes ahead there is no failure', () {
      for (final action in [
        DesktopStartAction.startFresh,
        DesktopStartAction.adopt,
        DesktopStartAction.replaceStale,
        DesktopStartAction.replaceOrphanApi,
      ]) {
        expect(desktopStartFailure(action), isNull, reason: '$action');
      }
    });
  });

  group('a daemon already running at start', () {
    DesktopStartDecision decide({
      bool portOpen = true,
      bool provable = true,
      bool lock = true,
      bool ours = true,
      bool orphanApi = false,
      bool applied = true,
      bool accepted = true,
    }) => desktopStartAction(
      apiPortOpen: portOpen,
      ownershipProvable: provable,
      muleLockPresent: lock,
      ourDaemonRunning: ours,
      ourOrphanApiRunning: orphanApi,
      secretsApplied: applied,
      currentPasswordAccepted: accepted,
    );

    test('nothing running: start', () {
      expect(
        decide(
          portOpen: false,
          lock: false,
          ours: false,
          applied: false,
          accepted: false,
        ).action,
        DesktopStartAction.startFresh,
      );
    });

    test('ours, with today\'s password: keep it', () {
      expect(decide(), (
        action: DesktopStartAction.adopt,
        resetAdminPassword: false,
      ));
    });

    test('ours with old secrets is restarted, not kept', () {
      // Before, an open port was enough to do nothing: after an update or a
      // reset keychain the old daemon refused every login.
      expect(decide(applied: false).action, DesktopStartAction.replaceStale);
      expect(decide(accepted: false).action, DesktopStartAction.replaceStale);
      expect(
        decide(portOpen: false, accepted: false).action,
        DesktopStartAction.replaceStale,
      );
    });

    test('password refused but marked applied: rewrite it', () {
      // Two builds with different keychains on the same folder: the file has
      // the other one's password, and a restart that does not rewrite it is
      // refused again, forever.
      expect(decide(accepted: false), (
        action: DesktopStartAction.replaceStale,
        resetAdminPassword: true,
      ));
      // Not applied: `adminPasswordNeedsApplying` already rewrites it.
      expect(
        decide(applied: false, accepted: false).resetAdminPassword,
        isFalse,
      );
      // Port closed: no login was tried, no refusal to read.
      expect(
        decide(portOpen: false, accepted: false).resetAdminPassword,
        isFalse,
      );
    });

    test('an orphaned amuleapi on our folder is replaced', () {
      // With amuled dead, amuleapi can stay alive on the port: before, the
      // engine never started again, with a log blaming another process.
      expect(
        decide(ours: false, orphanApi: true).action,
        DesktopStartAction.replaceOrphanApi,
      );
      expect(
        decide(portOpen: false, ours: false, orphanApi: true).action,
        DesktopStartAction.replaceOrphanApi,
      );
    });

    test('someone else\'s port is left alone', () {
      expect(decide(ours: false).action, DesktopStartAction.leaveAlone);
      expect(
        decide(lock: false, ours: false).action,
        DesktopStartAction.leaveAlone,
      );
    });

    test('without the process list a muleLock is not proven stale, and stops '
        'the start', () {
      // Deleting it started a second amuled next to a live one with amuleapi
      // down: a closed port does not say amuled is not there.
      expect(
        decide(provable: false, portOpen: false, ours: false).action,
        DesktopStartAction.lockNotProvable,
      );
      expect(
        decide(
          provable: false,
          portOpen: false,
          lock: false,
          ours: false,
        ).action,
        DesktopStartAction.startFresh,
      );
      expect(
        decide(provable: false, lock: false, ours: false).action,
        DesktopStartAction.leaveAlone,
      );
    });
  });

  group('proof that the daemon is ours', () {
    const dir = '/Users/x/Library/Application Support/Engine/amule';

    test('the pid is read from muleLock only in amuled\'s format', () {
      expect(pidFromMuleLock('18971\namuled\n'), 18971);
      expect(pidFromMuleLock('18971\n'), isNull);
      expect(pidFromMuleLock('18971\namule\n'), isNull);
      expect(pidFromMuleLock('abc\namuled\n'), isNull);
      expect(pidFromMuleLock('0\namuled\n'), isNull);
    });

    test('amuled on our folder, even with spaces in the path', () {
      expect(
        isOurDaemonCommand(
          commandLine: '/app/bin/amuled --config-dir=$dir --log-stdout',
          configDir: dir,
          separator: '/',
        ),
        isTrue,
      );
    });

    test('another program, or another folder, no', () {
      bool ours(String commandLine) => isOurDaemonCommand(
        commandLine: commandLine,
        configDir: dir,
        separator: '/',
      );

      // A pid reused by another process.
      expect(ours('/usr/bin/vim notes.txt'), isFalse);
      // amuleapi has the same folder, but muleLock's pid is amuled's.
      expect(ours('/app/bin/amuleapi --config-dir=$dir --log-stdout'), isFalse);
      // A folder that starts like ours.
      expect(
        ours('/app/bin/amuled --config-dir=${dir}2 --log-stdout'),
        isFalse,
      );
      expect(ours('/app/bin/amuled --config-dir=/tmp/other'), isFalse);
    });

    test('amuleapi is recognised with the folder as amuled passes it', () {
      bool api(String commandLine) => isOurApiCommand(
        commandLine: commandLine,
        configDir: dir,
        separator: '/',
      );

      // This is how amuled launches it: the folder with a trailing slash.
      expect(
        api(
          '/app/bin/amuleapi --config-dir=$dir/ --bind=127.0.0.1 '
          '--http-port=4713 --host=127.0.0.1 --port=4712',
        ),
        isTrue,
      );
      expect(api('/app/bin/amuleapi --config-dir=$dir'), isTrue);
      expect(api('/app/bin/amuled --config-dir=$dir/ --log-stdout'), isFalse);
      expect(api('/app/bin/amuleapi --config-dir=${dir}2/ --bind=x'), isFalse);
      expect(api('/app/bin/amuleapi --config-dir=/tmp/other/'), isFalse);
    });

    test('Windows command lines are split as Windows does', () {
      expect(
        windowsCommandLineArguments(
          r'"C:\Program Files\App\bin\amuleapi.exe" '
          r'"--config-dir=C:\Users\x\amule\\" "--bind=127.0.0.1"',
        ),
        [
          r'C:\Program Files\App\bin\amuleapi.exe',
          r'--config-dir=C:\Users\x\amule\',
          '--bind=127.0.0.1',
        ],
      );
      expect(windowsCommandLineArguments(r'a\\b  "c d"\"e  ""'), [
        r'a\\b',
        'c d"e',
        '',
      ]);
      expect(windowsCommandLineArguments(r'say \"hello\"'), ['say', '"hello"']);
    });

    test(
      'on Windows the daemon and amuleapi are recognised from the real line',
      () {
        const winDir = r'C:\Users\Nina Rossi\AppData\Roaming\Engine\amule';
        bool daemon(String commandLine) => isOurDaemonCommand(
          commandLine: commandLine,
          configDir: winDir,
          separator: r'\',
        );
        bool api(String commandLine) => isOurApiCommand(
          commandLine: commandLine,
          configDir: winDir,
          separator: r'\',
        );

        // As Dart launches it: quotes only where there are spaces.
        expect(
          daemon(
            r'C:\app\bin\amuled.exe '
            r'"--config-dir=C:\Users\Nina Rossi\AppData\Roaming\Engine\amule" '
            '--log-stdout',
          ),
          isTrue,
        );
        // As amuled launches it: everything quoted, the folder with a trailing
        // `\`, which before the quote is written doubled.
        expect(
          api(
            r'"C:\app\bin\amuleapi.exe" '
            r'"--config-dir=C:\Users\Nina Rossi\AppData\Roaming\Engine\amule\\" '
            r'"--bind=127.0.0.1" "--http-port=4713"',
          ),
          isTrue,
        );
        // The Windows file system ignores case.
        expect(
          daemon(
            r'"C:\APP\BIN\AMULED.EXE" '
            r'"--config-dir=c:\users\nina rossi\appdata\roaming\engine\amule"',
          ),
          isTrue,
        );
        expect(
          daemon('C:\\app\\bin\\amuleapi.exe "--config-dir=$winDir"'),
          isFalse,
        );
        expect(
          daemon('C:\\app\\bin\\amuled.exe "--config-dir=${winDir}2"'),
          isFalse,
        );
        expect(daemon(r'C:\Windows\notepad.exe amuled.exe'), isFalse);
        expect(daemon(''), isFalse);
      },
    );

    test('PowerShell\'s list: CRLF lines, and an empty command line', () {
      const winDir = r'C:\Users\x\AppData\Roaming\Engine\amule';
      const listing =
          '4120 "C:\\app\\bin\\amuled.exe" --config-dir=$winDir --log-stdout\r\n'
          '6876 "C:\\app\\bin\\amuleapi.exe" "--config-dir=$winDir\\\\"\r\n'
          // A process of another user: the command line cannot be read.
          '7000 \r\n';

      expect(commandLineOf(psOutput: listing, pid: 4120), startsWith('"C:'));
      expect(commandLineOf(psOutput: listing, pid: 7000), '');
      expect(commandLineOf(psOutput: listing, pid: 1), isNull);
      expect(
        ourApiPids(psOutput: listing, configDir: winDir, separator: r'\'),
        [6876],
      );
    });

    test(
      'a process list that does not finish is cut short, and proves nothing',
      () async {
        // A stalled WMI held the start and the exit forever.
        final watch = Stopwatch()..start();
        expect(
          await readProcessList(
            () => Process.start('/bin/sleep', ['30']),
            timeout: const Duration(milliseconds: 200),
          ),
          isNull,
        );
        expect(watch.elapsed, lessThan(const Duration(seconds: 10)));
        expect(
          await readProcessList(
            () => Process.start('/bin/sh', ['-c', 'echo 1 x; exit 3']),
            timeout: const Duration(seconds: 10),
          ),
          isNull,
          reason: 'exited with an error',
        );
        expect(
          await readProcessList(
            () => Process.start('/non/esiste', []),
            timeout: const Duration(seconds: 10),
          ),
          isNull,
        );
        expect(
          await readProcessList(
            () => Process.start('/bin/echo', ['42 /app/bin/amuled']),
            timeout: const Duration(seconds: 10),
          ),
          '42 /app/bin/amuled\n',
        );
      },
      skip: Platform.isWindows ? 'POSIX commands' : false,
    );

    test('from ps\'s list only our amuleapis', () {
      const psOutput =
          '    1 /sbin/launchd\n'
          '24125 /app/bin/amuled --config-dir=$dir --log-stdout\n'
          '24143 /app/bin/amuleapi --config-dir=$dir/ --bind=127.0.0.1\n'
          '  812 /other/amuleapi --config-dir=/home/other/amule/ --bind=x\n'
          '  900 /usr/bin/vim amuleapi --config-dir=$dir/\n';

      expect(ourApiPids(psOutput: psOutput, configDir: dir, separator: '/'), [
        24143,
      ]);
    });
  });
}
