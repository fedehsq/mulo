/// A preview of an audio/video file while it downloads: a player over
/// media_kit and the widget that shows it.
///
/// A preview, enough to tell whether the file is the right one, not
/// streaming: the file arrives in pieces, and the player seeks only inside
/// the ones already on disk. Call [initializePreviewPlayer] once at startup.
library;

export 'src/gateway/media_kit_preview_gateway.dart'
    show MediaKitPreviewGateway, PreviewVideoOutput, initializePreviewPlayer;
// The reducer and its signals: a gateway over another player
// (`amule_player_media3`) publishes through the same rules.
export 'src/gateway/playback_reducer.dart'
    show
        BufferingSignal,
        DurationSignal,
        ErrorSignal,
        PlaybackTracking,
        PlayerSignal,
        PlayingSignal,
        PositionSignal,
        StopRequestedSignal,
        reducePlayback;
export 'src/gateway/preview_player_gateway.dart';
export 'src/models/preview_format.dart';
export 'src/models/preview_playback.dart';
export 'src/models/preview_range.dart';
export 'src/widgets/preview_player_style.dart';
export 'src/widgets/preview_player_view.dart';
export 'src/widgets/preview_range_bar.dart';
export 'src/widgets/snap_to_available.dart';
