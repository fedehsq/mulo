import 'package:amule_api/amule_api.dart';
import 'package:amule_engine/amule_engine.dart';
import 'package:amule_engine/testing.dart';
import 'package:amule_lan/amule_lan.dart';
import 'package:hooks_riverpod/misc.dart';
import 'package:mule/providers/amule_providers.dart';
import 'package:mule/providers/engine_gateway.dart';
import 'package:mule/providers/engine_sync_service.dart';
import 'package:mule/providers/paired_phones_service.dart';
import 'package:mule/providers/pairing_offer_service.dart';
import 'package:mule/providers/preview_service.dart';
import 'package:mule/providers/search_service.dart';
import 'package:mulo_shared/services/paired_phones_service.dart';

import 'preview.dart';

/// The engine overrides every screen wants, written once: the gateway (a fake
/// one, if the test passes none), the preview with no files to watch, and the
/// services and the repository the test built.
///
/// Whoever does not pass [sync], [search] or [repository] does not have them:
/// a screen that reads them says so with the stub's `UnimplementedError`, as
/// in a test written by hand. [preview] replaces [noPreviews].
/// [pairingOffers] is for the pairing confirmation. Without [pairedPhones]
/// this device is not a home sharing client, like the phone: no «Sul
/// telefono».

List<Override> engineOverrides({
  EngineSyncService? sync,
  EngineGateway? gateway,
  SearchService? search,
  P2pEngineRepository? repository,
  PreviewService? preview,
  PairingOfferService? pairingOffers,
  PairedPhonesService? pairedPhones,
}) => [
  if (sync != null) engineSyncServiceProvider.overrideWithValue(sync),
  if (preview != null)
    previewServiceProvider.overrideWithValue(preview)
  else
    noPreviews,
  engineGatewayProvider.overrideWithValue(gateway ?? FakeEngineGateway()),
  if (search != null) searchServiceProvider.overrideWithValue(search),
  if (repository != null) amuleRepositoryProvider.overrideWithValue(repository),
  if (pairingOffers != null)
    pairingOfferServiceProvider.overrideWithValue(pairingOffers),
  pairedPhonesServiceProvider.overrideWithValue(pairedPhones),
];
