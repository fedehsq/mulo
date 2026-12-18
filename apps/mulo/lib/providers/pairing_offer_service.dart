import 'package:amule_lan/amule_lan.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'pairing_offer_service.g.dart';

/// The pairing offer that arrived with the QR's link, and its clock. Built by
/// `bootstrap.dart`: the link arrives whenever it likes, even before any
/// screen.
@Riverpod(keepAlive: true)
PairingOfferService pairingOfferService(Ref ref) =>
    throw UnimplementedError('overridden in bootstrap.dart');
