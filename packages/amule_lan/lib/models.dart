/// The models and exceptions of home sharing: everything the UI may see, and
/// nothing else.
///
/// A library of its own, like the other packages' `models.dart`: a screen
/// that imports a model does not get the services or the transport with it.
library;

export 'src/exceptions/lan_exception.dart';
export 'src/models/lan_interface.dart';
export 'src/models/lan_serve.dart';
export 'src/models/lan_service_address.dart';
export 'src/models/paired_phone.dart';
export 'src/models/pairing_announce.dart';
export 'src/models/pairing_claim.dart';
export 'src/models/pairing_listener_state.dart';
export 'src/models/pairing_offer.dart';
export 'src/models/pairing_offer_decision.dart';
export 'src/models/pairing_offer_facts.dart';
export 'src/models/pairing_offer_state.dart';
export 'src/models/phone_file.dart';
export 'src/models/phone_info.dart';
export 'src/models/phone_location.dart';
