import CoreAudio
import Testing
@testable import MixerCore

@Suite struct GroupResolverTests {
    private let apps: [pid_t: AppInfo] = [
        100: AppInfo(bundleID: "com.spotify.client", name: "Spotify", isRegularApp: true),
        101: AppInfo(bundleID: "com.spotify.client.helper", name: "Spotify Helper", isRegularApp: false),
        200: AppInfo(bundleID: "com.apple.PowerChime", name: "PowerChime", isRegularApp: false),
        300: AppInfo(bundleID: "com.apple.logic10", name: "Logic Pro", isRegularApp: true),
        400: AppInfo(bundleID: "company.thebrowser.dia", name: "dia", isRegularApp: true),
        500: AppInfo(bundleID: "com.matt.AppVolumeMixer", name: "App Volume Mixer", isRegularApp: true),
    ]

    private func resolve(_ records: [AudioProcessRecord]) -> [AppGroup] {
        GroupResolver.resolve(records, ownPID: 500, excludedBundleIDs: GroupResolver.defaultExcluded,
                              appInfo: { apps[$0] })
    }

    private func record(_ obj: AudioObjectID, pid: pid_t, responsible: pid_t, running: Bool = false) -> AudioProcessRecord {
        AudioProcessRecord(objectID: obj, pid: pid, bundleID: apps[pid]?.bundleID,
                           isRunningOutput: running, responsiblePID: responsible)
    }

    @Test func helperJoinsItsResponsibleApp() {
        let groups = resolve([record(12, pid: 101, responsible: 100, running: true),
                              record(11, pid: 100, responsible: 100)])
        #expect(groups == [AppGroup(bundleID: "com.spotify.client", name: "Spotify", appPID: 100,
                                    processObjectIDs: [11, 12], isRunningOutput: true)])
    }

    @Test func daemonsAreExcluded() {
        #expect(resolve([record(20, pid: 200, responsible: 200, running: true)]).isEmpty)
    }

    @Test func ownProcessIsExcluded() {
        #expect(resolve([record(50, pid: 500, responsible: 500, running: true)]).isEmpty)
    }

    @Test func audioWorkstationsAreExcluded() {
        #expect(resolve([record(30, pid: 300, responsible: 300, running: true)]).isEmpty)
    }

    @Test func groupsAreSortedByNameCaseInsensitively() {
        let groups = resolve([record(11, pid: 100, responsible: 100),
                              record(40, pid: 400, responsible: 400)])
        #expect(groups.map(\.name) == ["dia", "Spotify"])
    }
}
