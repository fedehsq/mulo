import Foundation
import Testing

@testable import AmuleEngineCore

@Suite struct KeepAliveDecisionsTests {
    // Only while there is something to keep alive: the battery is the cost,
    // and the switch alone is not a reason to pay it.
    @Test func onlyWithTheSwitchOnARunningEngineThatDownloads() {
        #expect(keepAliveWanted(enabled: true, phase: .running, downloading: true, streaming: false))
        #expect(!keepAliveWanted(enabled: false, phase: .running, downloading: true, streaming: false))
        #expect(!keepAliveWanted(enabled: true, phase: .running, downloading: false, streaming: false))
        // «Ferma», «Wi-Fi only» on mobile data, a failure, a start not over.
        for phase in [EnginePhase.stopped, .waitingForWifi, .failed, .starting] {
            #expect(!keepAliveWanted(enabled: true, phase: phase, downloading: true, streaming: false))
        }
    }

    // A paired device playing a file is worth it whatever the engine does:
    // sharing serves after «Ferma» too. The switch still decides.
    @Test func aStreamIsWorthItWithTheEngineInAnyPhase() {
        for phase in [EnginePhase.running, .stopped, .waitingForWifi, .failed, .starting] {
            #expect(keepAliveWanted(enabled: true, phase: phase, downloading: false, streaming: true))
            #expect(!keepAliveWanted(enabled: false, phase: phase, downloading: true, streaming: true))
        }
    }

    // amuled says `downloading` of a file nobody has: that alone must not
    // drain the battery all night (the desktop's rule).
    @Test func aDownloadWithNobodyToDownloadFromIsNotWorthIt() {
        #expect(!downloadsWorthKeepingAlive([DownloadActivity(status: "downloading")]))
        #expect(
            !downloadsWorthKeepingAlive([DownloadActivity(status: "waiting", totalSources: 3, unavailableSources: 3)]))
        #expect(downloadsWorthKeepingAlive([DownloadActivity(status: "waiting", totalSources: 3, unavailableSources: 2)]))
        #expect(downloadsWorthKeepingAlive([DownloadActivity(status: "downloading", speedBytesPerSecond: 1)]))
        #expect(downloadsWorthKeepingAlive([DownloadActivity(status: "downloading", transferringSources: 1)]))
        #expect(!downloadsWorthKeepingAlive([]))
    }

    // A file finishing in the background must finish: it is hashed and moved.
    @Test func workOnTheDiskIsWorthItAndPausedOrFinishedIsNot() {
        for status in ["hashing", "allocating", "completing"] {
            #expect(downloadsWorthKeepingAlive([DownloadActivity(status: status)]))
        }
        for status in ["paused", "stopped", "completed", "erroneous", "insufficient_disk", "new"] {
            #expect(!downloadsWorthKeepingAlive([DownloadActivity(status: status, speedBytesPerSecond: 9)]))
        }
    }

    // `amule_api`'s `downloadsInProgress` decides the same in Dart, and its
    // suite reads the same file (packages/amule_api/test/fixtures/README.md):
    // a rule changed on one side only goes red on the other.
    @Test func theSharedFixtureGivesTheSameVerdictsAsDart() throws {
        let fixture = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .appendingPathComponent("../../../../../amule_api/test/fixtures/downloads_in_progress.json")
            .standardizedFileURL
        let root = try JSONSerialization.jsonObject(with: Data(contentsOf: fixture)) as? [String: Any]
        let cases = try #require(root?["cases"] as? [[String: Any]])
        #expect(!cases.isEmpty)
        for entry in cases {
            let name = entry["name"] as? String ?? "?"
            let activities = try #require(downloadActivitiesOf(json: entry["body"]), "\(name)")
            #expect(
                downloadsWorthKeepingAlive(activities) == (entry["worth_keeping_alive"] as? Bool), "\(name)")
        }
    }

    @Test func theDownloadsAreReadFromAmuleapisBody() {
        let body: [String: Any] = [
            "downloads": [
                [
                    "hash": "x", "status": "downloading", "speed_bytes_per_second": 1200,
                    "sources": ["total": 4, "transferring": 2, "unavailable": 1],
                ],
                ["hash": "y"],
            ]
        ]
        #expect(
            downloadActivitiesOf(json: body)
                == [
                    DownloadActivity(
                        status: "downloading", speedBytesPerSecond: 1200, transferringSources: 2, totalSources: 4,
                        unavailableSources: 1)
                ])
        #expect(downloadActivitiesOf(json: ["error": "x"]) == nil)
        #expect(downloadActivitiesOf(json: nil) == nil)
    }

    @Test func itStartsWhenWantedAndStopsWhenNot() {
        #expect(keepAliveAudioStep(event: .check, wanted: true, interrupted: false, playing: false) == (false, .start))
        #expect(keepAliveAudioStep(event: .check, wanted: true, interrupted: false, playing: true) == (false, .none))
        #expect(keepAliveAudioStep(event: .check, wanted: false, interrupted: false, playing: true) == (false, .stop))
        #expect(keepAliveAudioStep(event: .check, wanted: false, interrupted: false, playing: false) == (false, .none))
    }

    // A call: activating during it fails or takes its audio. Nothing until
    // it ends — then back, whatever `shouldResume` says, since silence
    // disturbs nobody and without it the download is suspended.
    @Test func aCallPausesItAndItsEndResumesIt() {
        #expect(
            keepAliveAudioStep(event: .interruptionBegan, wanted: true, interrupted: false, playing: true)
                == (true, .none))
        #expect(keepAliveAudioStep(event: .check, wanted: true, interrupted: true, playing: false) == (true, .none))
        #expect(
            keepAliveAudioStep(event: .routeChanged, wanted: true, interrupted: true, playing: false) == (true, .none))
        #expect(
            keepAliveAudioStep(event: .interruptionEnded, wanted: true, interrupted: true, playing: false)
                == (false, .start))
        // Ended after the downloads did: nothing to restart.
        #expect(
            keepAliveAudioStep(event: .interruptionEnded, wanted: false, interrupted: true, playing: false)
                == (false, .none))
    }

    // An app suspended during the call may never hear it end: coming back to
    // the foreground clears the interruption, or it would wait forever.
    @Test func comingBackClearsAnInterruptionThatNeverEnded() {
        #expect(
            keepAliveAudioStep(event: .becameActive, wanted: true, interrupted: true, playing: false)
                == (false, .start))
    }

    // Headphones out can stop the player: a route change looks again.
    @Test func aRouteChangeRestartsAStoppedPlayer() {
        #expect(
            keepAliveAudioStep(event: .routeChanged, wanted: true, interrupted: false, playing: false)
                == (false, .start))
    }

    // After a media server reset the old player is dead even if it says
    // otherwise: a new one.
    @Test func aMediaServicesResetRebuildsThePlayer() {
        #expect(
            keepAliveAudioStep(event: .mediaServicesReset, wanted: true, interrupted: true, playing: true)
                == (false, .rebuild))
        // Not wanted at the reset: the dead player is dropped all the same,
        // and the next wanted look starts (and so builds) a new one.
        #expect(
            keepAliveAudioStep(event: .mediaServicesReset, wanted: false, interrupted: false, playing: true)
                == (false, .discard))
        #expect(keepAliveAudioStep(event: .check, wanted: true, interrupted: false, playing: false) == (false, .start))
    }

    @Test func theSilenceIsAValidWav() {
        let wav = silentWav(seconds: 1, sampleRate: 8000)
        #expect(wav.count == 44 + 16000)
        #expect(Array(wav[0..<4]) == Array("RIFF".utf8))
        #expect(Array(wav[8..<16]) == Array("WAVEfmt ".utf8))
        #expect(Array(wav[36..<40]) == Array("data".utf8))
        // RIFF size: the file minus its first 8 bytes.
        #expect(Int(wav[4]) | Int(wav[5]) << 8 | Int(wav[6]) << 16 | Int(wav[7]) << 24 == wav.count - 8)
        #expect(wav[44...].allSatisfy { $0 == 0 })
    }
}
