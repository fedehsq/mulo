import 'package:amule_lan/amule_lan.dart';
import 'package:amule_player/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mule/providers/amule_providers.dart';
import 'package:mule/providers/phone_pairing_session_factory.dart';
import 'package:mule/providers/phone_playback_factory.dart';
import 'package:mulo_shared/models/paired_phones.dart';
import 'package:mulo_shared/services/phone_pairing_session.dart';
import 'package:mulo_shared/services/phone_playback_controller.dart';
import 'package:mulo_shared/testing.dart';

import '../support/container.dart';
import '../support/harness.dart';

void main() {
  test('«Sul telefono» exists only where bootstrap built the service', () {
    expect(
      createContainer(
        overrides: engineOverrides(),
      ).read(phoneClientAvailableProvider),
      isFalse,
    );
    expect(
      createContainer(
        overrides: engineOverrides(pairedPhones: FakePairedPhonesService()),
      ).read(phoneClientAvailableProvider),
      isTrue,
    );
  });

  test('the paired phones mirror the service, and «Dimentica» goes through '
      'it', () async {
    final phones = FakePairedPhonesService(phones: [testPhone()]);
    final container = createContainer(
      overrides: engineOverrides(pairedPhones: phones),
    );
    container.listen(pairedPhonesProvider, (_, _) {});

    expect(
      container.read(pairedPhonesProvider).phones.single.pin,
      testPhonePin,
    );

    await container.read(pairedPhonesProvider.notifier).forget(testPhonePin);

    expect(phones.forgotten, [testPhonePin]);
    expect(container.read(pairedPhonesProvider).phones, isEmpty);
  });

  test(
    'the files are asked for on entering, and «Riprova» asks again',
    () async {
      final phones = FakePairedPhonesService()
        ..filesAnswer = const PhoneFilesNotFound();
      final container = createContainer(
        overrides: engineOverrides(pairedPhones: phones),
      );
      final provider = phoneFilesControllerProvider(testPhonePin);
      container.listen(provider, (_, _) {});

      expect(await container.read(provider.future), isA<PhoneFilesNotFound>());

      phones.filesAnswer = PhoneFilesLoaded([testPhoneFile()]);
      container.read(provider.notifier).retry();

      expect(await container.read(provider.future), isA<PhoneFilesLoaded>());
      expect(phones.filesCalls, 2);
    },
  );

  test('the QR opens the listener with the screen, and closes it when the '
      'screen goes', () async {
    final listener = FakePairingListener();
    final container = createContainer(
      overrides: [
        ...engineOverrides(),
        phonePairingSessionFactoryProvider.overrideWithValue(
          () => PhonePairingSession(listener: listener, onPaired: () {}),
        ),
      ],
    );
    final subscription = container.listen(phonePairingProvider, (_, _) {});
    await Future<void>.value();

    expect(listener.opens, 1);
    expect(
      container.read(phonePairingProvider).listener,
      isA<PairingWaiting>(),
    );

    subscription.close();
    await container.pump();

    expect(listener.closes, 1, reason: 'the LAN listener lives with the QR');
  });

  test('the phone player closes with its screen', () async {
    final player = FakePreviewPlayerGateway();
    final container = createContainer(
      overrides: [
        ...engineOverrides(),
        phonePlaybackFactoryProvider.overrideWithValue(
          (pin, fileId) => PhonePlaybackController(
            pin: pin,
            fileId: fileId,
            phones: FakePairedPhonesService(),
            player: player,
          ),
        ),
      ],
    );
    final provider = phonePlaybackProvider(testPhonePin, testPhoneFile().id);
    final subscription = container.listen(provider, (_, _) {});
    expect(container.read(provider.notifier).player, same(player));

    subscription.close();
    await container.pump();

    expect(player.disposed, isTrue);
  });
}
