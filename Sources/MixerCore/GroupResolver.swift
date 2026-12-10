import CoreAudio
import Foundation

public struct AudioProcessRecord: Equatable, Sendable {
    public var objectID: AudioObjectID
    public var pid: pid_t
    public var bundleID: String?
    public var isRunningOutput: Bool
    public var responsiblePID: pid_t

    public init(objectID: AudioObjectID, pid: pid_t, bundleID: String?, isRunningOutput: Bool, responsiblePID: pid_t) {
        self.objectID = objectID
        self.pid = pid
        self.bundleID = bundleID
        self.isRunningOutput = isRunningOutput
        self.responsiblePID = responsiblePID
    }
}

public struct AppInfo: Equatable, Sendable {
    public var bundleID: String
    public var name: String
    public var isRegularApp: Bool

    public init(bundleID: String, name: String, isRegularApp: Bool) {
        self.bundleID = bundleID
        self.name = name
        self.isRegularApp = isRegularApp
    }
}

public struct AppGroup: Equatable, Sendable {
    public var bundleID: String
    public var name: String
    public var appPID: pid_t
    /// Sorted ascending.
    public var processObjectIDs: [AudioObjectID]
    /// True when any member process is running output.
    public var isRunningOutput: Bool
}

/// Groups Core Audio process objects (including helpers) under the regular app responsible for them.
public enum GroupResolver {
    public static let defaultExcluded: Set<String> = [
        "com.apple.logic10", "com.apple.garageband10", "com.ableton.live", "com.avid.ProTools",
    ]

    public static func resolve(_ records: [AudioProcessRecord], ownPID: pid_t,
                               excludedBundleIDs: Set<String>,
                               appInfo: (pid_t) -> AppInfo?) -> [AppGroup] {
        var groups: [String: AppGroup] = [:]
        for record in records {
            let owner = record.responsiblePID > 0 ? record.responsiblePID : record.pid
            if owner == ownPID || record.pid == ownPID { continue }

            let resolved: (info: AppInfo, pid: pid_t)
            if let info = appInfo(owner), info.isRegularApp {
                resolved = (info, owner)
            } else if let info = appInfo(record.pid), info.isRegularApp {
                resolved = (info, record.pid)
            } else {
                continue
            }
            let bundleID = resolved.info.bundleID
            if excludedBundleIDs.contains(bundleID) { continue }

            if var group = groups[bundleID] {
                group.processObjectIDs.append(record.objectID)
                group.isRunningOutput = group.isRunningOutput || record.isRunningOutput
                groups[bundleID] = group
            } else {
                groups[bundleID] = AppGroup(bundleID: bundleID, name: resolved.info.name, appPID: resolved.pid,
                                            processObjectIDs: [record.objectID],
                                            isRunningOutput: record.isRunningOutput)
            }
        }
        return groups.values
            .map { var g = $0; g.processObjectIDs.sort(); return g }
            .sorted {
                let order = $0.name.localizedCaseInsensitiveCompare($1.name)
                return order == .orderedSame ? $0.bundleID < $1.bundleID : order == .orderedAscending
            }
    }
}
