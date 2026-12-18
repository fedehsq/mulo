// Pigeon's input: the contract between the player's Android surface (a
// `SurfaceView` in a platform view) and the gateway. Regenerate from
// `packages/amule_player/` with
// `fvm dart run pigeon --input pigeons/player_surface.dart`.
// Outside lib/: it is not the player's code, and nobody must import it.
import 'package:pigeon/pigeon.dart';

@ConfigurePigeon(
  PigeonOptions(
    dartOut: 'lib/src/bridges/player_surface.g.dart',
    dartPackageName: 'amule_player',
    kotlinOut: 'android/src/main/kotlin/amule/player/PlayerSurfaceBridge.g.kt',
    kotlinOptions: KotlinOptions(package: 'amule.player'),
  ),
)
/// Dart → Kotlin, one instance for every view.
@HostApi()
abstract class PlayerSurfaceHostApi {
  /// The acknowledgement: mpv no longer names [surfaceId] (`vo=null`,
  /// `wid=0` applied), and its JNI global reference can be deleted. The only
  /// way a reference is deleted while its view lives.
  void releaseSurface(int surfaceId);

  /// The player behind [viewId] is gone, and mpv names none of its surfaces:
  /// every reference of the view is deleted, and the view makes no more.
  void releaseView(int viewId);

  /// `Surface.setFrameRate` on [surfaceId], seamless only, where the API
  /// level has it; nothing on an unknown or released surface.
  void voteFrameRate(int surfaceId, double rate);

  /// The view that owns [surfaceId] keeps the screen on, or lets it sleep:
  /// media_kit keeps it on from its `Video` widget, which the surface output
  /// does not build. Nothing on an unknown or released surface.
  void setKeepScreenOn(int surfaceId, bool on);
}

/// Kotlin → Dart, on a channel suffixed with the platform view's id, so that
/// each gateway hears only its own view.
@FlutterApi()
abstract class PlayerSurfaceEvents {
  /// A surface is ready, or changed size: [wid] is the address of a JNI
  /// global reference to it, made once per surface ([surfaceId]).
  void onSurfaceChanged(int surfaceId, int wid, int width, int height);

  /// The surface is gone. Its reference stays until [PlayerSurfaceHostApi.
  /// releaseSurface].
  void onSurfaceDestroyed(int surfaceId);

  /// No reference could be made for a surface: media_kit's helper was not
  /// found by reflection (a media_kit upgrade), and mpv has nothing to draw
  /// on. Without it the audio played over a black picture, with no error.
  void onSurfaceUnavailable(String reason);
}
