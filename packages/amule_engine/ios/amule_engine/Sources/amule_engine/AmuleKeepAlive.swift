import AVFoundation
import AmuleEngineCore
import Foundation
import UIKit

/// The background keep-alive's effect: a silent loop on a mixable playback
/// session, which iOS does not suspend (docs/plans/ios.md, section 3;
/// phase 0 measured 14 min 40 s locked with no missed beat). Whether it
/// should play is the runner's [wanted]; what to do on each event is
/// `keepAliveAudioStep`. On the main thread only.
///
/// Mixable, so it never stops the person's music, and has no Now Playing
/// entry. The session is the app's one: the preview's player (mpv) sets it
/// too, so every look re-asserts the category before playing.
final class AmuleKeepAlive {
    private var player: AVAudioPlayer?
    private var interrupted = false
    private var wanted = false

    /// Called on the main thread when the silence starts or stops: home
    /// sharing's front serves in the background only while it plays.
    var onPlayingChanged: (() -> Void)?

    var playing: Bool { player?.isPlaying ?? false }

    init() {
        let center = NotificationCenter.default
        let session = AVAudioSession.sharedInstance()
        center.addObserver(forName: AVAudioSession.interruptionNotification, object: session, queue: .main) {
            [weak self] note in
            let type = (note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt)
                .flatMap(AVAudioSession.InterruptionType.init(rawValue:))
            switch type {
            case .began: self?.handle(.interruptionBegan)
            case .ended: self?.handle(.interruptionEnded)
            default: break
            }
        }
        center.addObserver(forName: AVAudioSession.routeChangeNotification, object: session, queue: .main) {
            [weak self] _ in self?.handle(.routeChanged)
        }
        center.addObserver(
            forName: AVAudioSession.mediaServicesWereResetNotification, object: session, queue: .main
        ) { [weak self] _ in self?.handle(.mediaServicesReset) }
        center.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) {
            [weak self] _ in self?.handle(.becameActive)
        }
    }

    /// From the runner, whenever its inputs change and at every poll.
    func set(wanted: Bool) {
        self.wanted = wanted
        handle(.check)
    }

    private func handle(_ event: KeepAliveAudioEvent) {
        let wasPlaying = playing
        defer { if playing != wasPlaying { onPlayingChanged?() } }
        let step = keepAliveAudioStep(
            event: event, wanted: wanted, interrupted: interrupted, playing: player?.isPlaying ?? false)
        if step.interrupted != interrupted {
            engineLog.info("Keep-alive audio \(step.interrupted ? "interrupted" : "no longer interrupted", privacy: .public)")
        }
        interrupted = step.interrupted
        switch step.effect {
        case .none: return
        case .start: start()
        case .stop: stop()
        case .rebuild:
            player = nil
            start()
        case .discard:
            player = nil
        }
    }

    private func start() {
        let session = AVAudioSession.sharedInstance()
        do {
            // Exactly mixable: an option another player of the app set
            // (`.duckOthers`, say) would lower the person's music for silence.
            if session.category != .playback || session.categoryOptions != [.mixWithOthers] {
                try session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
            }
            try session.setActive(true)
            if player == nil {
                let loop = try AVAudioPlayer(data: Data(silentWav()))
                loop.numberOfLoops = -1
                player = loop
            }
            if player?.play() == true {
                engineLog.info("Keep-alive audio on")
            } else {
                engineLog.error("Keep-alive audio did not start: tried again at the next look")
            }
        } catch {
            // The next poll tries again (`playing` stays false).
            engineLog.error("Keep-alive audio failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// The loop only: the session is left active. Deactivating it stops
    /// every player of the app with it — the preview's sound, when the last
    /// download finishes while the person watches — and a mixable session
    /// interrupted nobody, so there is nobody to hand the audio back to.
    /// With nothing playing, iOS suspends the app all the same.
    private func stop() {
        player?.stop()
        engineLog.info("Keep-alive audio off")
    }
}
