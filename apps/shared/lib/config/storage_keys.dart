/// The keys the app writes into the system keychain.
///
/// Stable, like `secretsKey` in `engine_config.dart`: a new key means an empty
/// store, and the phones already paired would have to be paired again with
/// the QR. Prefix `mule.`, the package name (CLAUDE.md, *Persistence*).
const String pairedPhonesKey = 'mule.paired_phones';
