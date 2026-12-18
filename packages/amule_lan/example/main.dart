// A command-line client for a phone that is already paired:
//
//   dart run example/main.dart <host> <port> <pin> <token> [file id]
//
// [pin] is the SHA-256 of the phone's certificate and [token] the token QR
// pairing returned (`PairingListenerService`, which saves them in a
// `PairedPhoneStore`). Lists the phone's finished files; with an id, serves
// that file on the loopback and prints the URL to give a player.
import 'dart:io';

import 'package:amule_lan/amule_lan.dart';

Future<void> main(List<String> args) async {
  if (args.length < 4) {
    stderr.writeln('usage: main.dart <host> <port> <pin> <token> [file id]');
    exitCode = 2;
    return;
  }
  final [host, port, pin, token, ...rest] = args;

  // A client that trusts no root: it accepts only the certificate with this
  // pin.
  final http = const PinnedHttpClientFactory().create(pin);
  final phone = PhoneApiClient(
    http: http,
    host: host,
    port: int.parse(port),
    token: token,
  );
  try {
    final info = await phone.info();
    stdout.writeln('the phone knows this client as "${info.clientName}"');
    final files = await phone.files();
    for (final file in files) {
      stdout.writeln(
        '${file.id}  ${file.kind.name}  ${file.sizeBytes} B  ${file.name}',
      );
    }

    if (rest.isEmpty) return;
    final file = files.firstWhere((file) => file.id == rest.first);
    final proxy = LanStreamProxy();
    final url = await proxy.start(
      phone,
      file.id,
      extension: file.name.split('.').last,
    );
    stdout.writeln('play $url — press Enter to stop');
    await stdin.first;
    await proxy.stop();
  } on LanException catch (error) {
    stderr.writeln('$error');
    exitCode = 1;
  } finally {
    http.close();
  }
}
