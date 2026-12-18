import 'package:amule_api/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mule/bridges/desktop_shell.g.dart';
import 'package:mule/services/desktop_shell_gateway.dart';

// The channel and the codec are the contract with the Swift runner: the test
// drives them with encoded messages, not by calling the bridge by hand.
const _channel =
    'dev.flutter.pigeon.mule.DesktopShellHostApi.notifyDownloadFinished';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  tearDown(() => messenger.setMockMessageHandler(_channel, null));

  test('sends the runner the name of the finished file', () async {
    final received = <Object?>[];
    messenger.setMockMessageHandler(_channel, (message) async {
      received.add(
        DesktopShellHostApi.pigeonChannelCodec.decodeMessage(message),
      );
      return DesktopShellHostApi.pigeonChannelCodec.encodeMessage(<Object?>[]);
    });

    await DesktopShellGateway().notifyDownloadFinished(
      aDownload(name: 'Big Buck Bunny.mkv'),
    );

    expect(received, [
      ['Big Buck Bunny.mkv'],
    ]);
  });

  test('does not throw without a runner that answers', () async {
    // Linux and Windows, today: no native side registered on the channel.
    await expectLater(
      DesktopShellGateway().notifyDownloadFinished(aDownload()),
      completes,
    );
  });

  group('the folder picker', () {
    const chooseChannel =
        'dev.flutter.pigeon.mule.DesktopShellHostApi.chooseFolder';
    tearDown(() => messenger.setMockMessageHandler(chooseChannel, null));

    void answer(String? path) => messenger.setMockMessageHandler(
      chooseChannel,
      (_) async =>
          DesktopShellHostApi.pigeonChannelCodec.encodeMessage(<Object?>[path]),
    );

    test('returns the chosen path, and null when cancelled', () async {
      answer('/Volumes/Disco/Film');
      expect(await DesktopShellGateway().chooseFolder(), '/Volumes/Disco/Film');

      answer(null);
      expect(await DesktopShellGateway().chooseFolder(), isNull);
    });

    test('without a runner that answers it counts as cancelling', () async {
      expect(await DesktopShellGateway().chooseFolder(), isNull);
    });
  });
}
