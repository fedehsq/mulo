import Testing

@testable import AmuleEngineCore

@Suite struct EngineDecisionsTests {
    @Test func aFailureWinsBecauseNothingRestartsTheEngineInProcess() {
        #expect(
            enginePhaseOf(wanted: true, started: true, suspended: false, applied: true, failure: .gaveUp) == .failed)
        #expect(enginePhaseOf(wanted: false, started: true, suspended: true, failure: .gaveUp) == .failed)
    }

    // «Ferma» does not end the engine on iOS, but Dart must see it stopped:
    // that is what holds its reads, and with them the automatic reconnection
    // that would undo the stop every 15 s. Stopped only once it is off the
    // networks, though: before, amuled still transfers.
    @Test func aStopReadsAsStoppedOnceTheEngineIsOffTheNetworks() {
        #expect(
            enginePhaseOf(wanted: false, started: true, suspended: false, applied: false, failure: nil) == .stopped)
        #expect(
            enginePhaseOf(wanted: false, started: true, suspended: false, applied: true, failure: nil) == .running)
        #expect(
            enginePhaseOf(wanted: true, started: true, suspended: true, applied: false, failure: nil)
                == .waitingForWifi)
        #expect(enginePhaseOf(wanted: false, started: false, suspended: false, failure: nil) == .stopped)
        #expect(enginePhaseOf(wanted: true, started: false, suspended: true, failure: nil) == .waitingForWifi)
    }

    // A start is not over when the threads are: amuled has not opened EC yet.
    @Test func runningOnlyOnceAmuleapiAnswersAndTheEngineIsOnTheNetworks() {
        #expect(
            enginePhaseOf(wanted: true, started: true, answered: true, suspended: false, applied: true, failure: nil)
                == .running)
        #expect(
            enginePhaseOf(wanted: true, started: true, answered: false, suspended: false, applied: true, failure: nil)
                == .starting)
        #expect(
            enginePhaseOf(wanted: true, started: true, answered: true, suspended: false, applied: nil, failure: nil)
                == .starting)
        #expect(
            enginePhaseOf(wanted: true, started: true, answered: true, suspended: false, applied: false, failure: nil)
                == .starting)
        #expect(enginePhaseOf(wanted: true, started: false, suspended: false, failure: nil) == .starting)
    }

    // On mobile data a peer queued for our files would otherwise keep its
    // upload slot: the limits go quiet, and come back only if still ours.
    @Test func theLimitsGoQuietAndComeBackOnlyIfUnchanged() {
        let person = EngineLimits(maxUploadKibps: 0, maxDownloadKibps: 0, maxConnections: 500)
        #expect(limitsToRecord(recorded: nil, current: person) == person)
        let quiet = quietLimits(after: person)
        #expect(limitsToRestore(recorded: person, current: quiet) == person)
        let changed = EngineLimits(maxUploadKibps: 100, maxDownloadKibps: 0, maxConnections: 500)
        #expect(limitsToRestore(recorded: person, current: changed) == nil)
        #expect(limitsToRestore(recorded: nil, current: quiet) == nil)
        #expect(
            engineLimitsOf(preferences: [
                "connection": [
                    "max_upload_kibibytes_per_second": 0, "max_download_kibibytes_per_second": 0,
                    "max_connection_count": 500,
                ]
            ]) == person)
        #expect(engineLimitsOf(preferences: ["connection": ["max_upload_kibibytes_per_second": 0]]) == nil)
        #expect(
            quietLimitsPatch()["connection"] as? [String: Int]
                == ["max_upload_kibibytes_per_second": 1, "max_connection_count": 0])
        #expect(
            engineLimitsPatch(person)["connection"] as? [String: Int]
                == [
                    "max_upload_kibibytes_per_second": 0, "max_download_kibibytes_per_second": 0,
                    "max_connection_count": 500,
                ])
    }

    // amuled's CheckUlDlRatio: an upload cap under 4 lowers the download
    // limit to 3 × it when that is higher or unlimited. Not recorded, a stop
    // left downloads at 3 KiB/s for good.
    @Test func theDownloadLimitAmuledLowersIsRecordedAndExpected() {
        #expect(
            quietLimits(after: EngineLimits(maxUploadKibps: 0, maxDownloadKibps: 0, maxConnections: 500))
                == EngineLimits(maxUploadKibps: 1, maxDownloadKibps: 3, maxConnections: 0))
        #expect(
            quietLimits(after: EngineLimits(maxUploadKibps: 50, maxDownloadKibps: 200, maxConnections: 500))
                .maxDownloadKibps == 3)
        // Already under the ratio: amuled leaves it.
        #expect(
            quietLimits(after: EngineLimits(maxUploadKibps: 50, maxDownloadKibps: 2, maxConnections: 500))
                .maxDownloadKibps == 2)
        let person = EngineLimits(maxUploadKibps: 50, maxDownloadKibps: 200, maxConnections: 500)
        #expect(
            limitsToRestore(
                recorded: person,
                current: EngineLimits(maxUploadKibps: 1, maxDownloadKibps: 3, maxConnections: 0)) == person)
    }

    // A record lost to a kill must not become the quiet values: the next
    // suspension would then "restore" a 1 KiB/s cap for good.
    @Test func quietValuesAreNeverRecordedAsThePersons() {
        let quiet = EngineLimits(maxUploadKibps: 1, maxDownloadKibps: 3, maxConnections: 0)
        #expect(limitsToRecord(recorded: nil, current: quiet) == nil)
        let person = EngineLimits(maxUploadKibps: 0, maxDownloadKibps: 0, maxConnections: 500)
        #expect(limitsToRecord(recorded: person, current: quiet) == person)
    }

    @Test func theThreadsStartOnlyWhenWantedOnAnAllowedNetworkAndOnce() {
        #expect(shouldStartEngine(wanted: true, suspended: false, started: false, failed: false))
        #expect(!shouldStartEngine(wanted: false, suspended: false, started: false, failed: false))
        #expect(!shouldStartEngine(wanted: true, suspended: true, started: false, failed: false))
        #expect(!shouldStartEngine(wanted: true, suspended: false, started: true, failed: false))
        #expect(!shouldStartEngine(wanted: true, suspended: false, started: false, failed: true))
    }

    @Test func connectionStepsFollowWhatWasApplied() {
        #expect(connectionStep(applied: nil, wanted: true) == .resume)
        #expect(connectionStep(applied: nil, wanted: false) == .suspend)
        #expect(connectionStep(applied: true, wanted: false) == .suspend)
        #expect(connectionStep(applied: false, wanted: true) == .resume)
        #expect(connectionStep(applied: true, wanted: true) == .none)
        #expect(connectionStep(applied: false, wanted: false) == .none)
        #expect(!connectionWanted(wanted: false, suspended: false))
        #expect(!connectionWanted(wanted: true, suspended: true))
    }

    // A download the person paused is theirs: a suspension that recorded it
    // would resume it with «Avvia».
    @Test func aSuspensionPausesOnlyWhatIsTransferring() {
        let downloads = [
            (hash: "a", status: "downloading"), (hash: "b", status: "paused"),
            (hash: "c", status: "waiting"), (hash: "d", status: "completed"),
            (hash: "e", status: "hashing"),
        ]
        #expect(downloadsToPause(downloads) == ["a", "c"])
    }

    @Test func wifiOnlyFollowsAndroidsRules() {
        #expect(decideNetworkAction(wifiOnly: true, unmetered: nil, suspended: false) == .none)
        #expect(
            decideNetworkAction(wifiOnly: true, unmetered: false, suspended: false, engineAlive: true)
                == .suspendLater)
        #expect(decideNetworkAction(wifiOnly: true, unmetered: false, suspended: false) == .suspendNow)
        #expect(
            decideNetworkAction(
                wifiOnly: true, unmetered: false, suspended: false, engineAlive: true, userToggled: true)
                == .suspendNow)
        #expect(
            decideNetworkAction(
                wifiOnly: true, unmetered: false, suspended: false, engineAlive: true, suspendPending: true)
                == .none)
        #expect(decideNetworkAction(wifiOnly: true, unmetered: true, suspended: true) == .resume)
        #expect(decideNetworkAction(wifiOnly: false, unmetered: false, suspended: true) == .resume)
        #expect(
            decideNetworkAction(wifiOnly: true, unmetered: true, suspended: false, suspendPending: true)
                == .cancelPending)
    }

    @Test func aHotspotIsMeteredWifiAndCellularIsMetered() {
        #expect(networkFactsOf(satisfied: false, wifi: true, wired: false, expensive: false) == nil)
        let hotspot = networkFactsOf(satisfied: true, wifi: true, wired: false, expensive: true)
        #expect(hotspot == NetworkFacts(unmetered: false, wifi: true))
        #expect(hotspot?.onMeteredWifi == true)
        #expect(
            networkFactsOf(satisfied: true, wifi: false, wired: false, expensive: true)
                == NetworkFacts(unmetered: false, wifi: false))
        #expect(
            networkFactsOf(satisfied: true, wifi: true, wired: false, expensive: false)
                == NetworkFacts(unmetered: true, wifi: true))
    }

    @Test func theStateFileRoundTripsAndDropsWhatIsNotAHash() {
        let hash = String(repeating: "0123456789abcdef", count: 2)
        let state = EngineStateFile(
            stoppedByUser: true, wifiOnly: false, pausedBySuspension: [hash],
            limitsBeforeSuspension: EngineLimits(maxUploadKibps: 0, maxDownloadKibps: 0, maxConnections: 500),
            backgroundKeepAlive: true)
        #expect(parseEngineState(serializeEngineState(state)) == state)
        #expect(parseEngineState(nil) == EngineStateFile())
        // Opt-in: a file written before the switch existed keeps it off.
        #expect(parseEngineState("stopped=false\n").backgroundKeepAlive == false)
        #expect(parseEngineState("paused=\(hash),../x,\n").pausedBySuspension == [hash])
        #expect(parseEngineState("stopped=false\n").wifiOnly == nil)
    }

    @Test func bootstrapFilesAreCheckedLikeOnAndroid() {
        #expect(needsBootstrapDownload(exists: false, length: 0, minBytes: serverMetMinBytes))
        #expect(needsBootstrapDownload(exists: true, length: 32, minBytes: serverMetMinBytes))
        #expect(!needsBootstrapDownload(exists: true, length: 33, minBytes: serverMetMinBytes))

        var serverMet = [UInt8](repeating: 0, count: 40)
        serverMet[0] = 0xE0
        serverMet[1] = 3
        #expect(isValidServerMet(serverMet))
        serverMet[0] = 0x3C  // `<`: an HTML error page.
        #expect(!isValidServerMet(serverMet))

        var nodes = [UInt8](repeating: 0, count: 80)
        nodes[4] = 2
        nodes[8] = 5
        #expect(isValidNodesDat(nodes))
        nodes[8] = 0
        #expect(!isValidNodesDat(nodes))
    }
}
