/// amule_player's gateway over Android's Media3 (ExoPlayer), tunneled where
/// the device allows, with mpv as the fallback for a file Media3 refuses.
///
/// Android only. Build it where the app would build `MediaKitPreviewGateway`,
/// and call amule_player's `initializePreviewPlayer` once at startup: the
/// fallback needs it.
library;

export 'src/gateway/media3_preview_gateway.dart' show Media3PreviewGateway;
