import AppKit
import Foundation
import IOKit.pwr_mgt

enum PowerAssertionDetector {
    nonisolated private static let relevantTypes: Set<String> = [
        "PreventUserIdleDisplaySleep",
        "PreventUserIdleSystemSleep",
        "NoDisplaySleepAssertion",
        "NoIdleSleepAssertion"
    ]

    nonisolated private static let mediaKeywords: [String] = [
        "playback",
        "audio",
        "video",
        "media",
        "wake lock",
        "playing",
        "htmlmediaelement"
    ]

    static func activeMediaBrowsers() -> Set<BrowserKind> {
        var runningPIDs: [BrowserKind: Set<Int32>] = [:]
        for kind in BrowserKind.allCases {
            let pids = RunningApps.processIDs(bundleIdentifier: kind.bundleIdentifier)
            if !pids.isEmpty {
                runningPIDs[kind] = pids
            }
        }
        guard !runningPIDs.isEmpty else { return [] }

        var raw: Unmanaged<CFDictionary>?
        guard IOPMCopyAssertionsByProcess(&raw) == kIOReturnSuccess,
              let cfDict = raw?.takeRetainedValue() else {
            return []
        }

        let nsDict = cfDict as NSDictionary
        var active: Set<BrowserKind> = []

        for (key, value) in nsDict {
            guard let ownerPID = (key as? NSNumber)?.int32Value,
                  let assertions = value as? [[String: Any]] else {
                continue
            }
            for item in assertions {
                let type = item[kIOPMAssertionTypeKey] as? String ?? ""
                let name = item[kIOPMAssertionNameKey] as? String ?? ""

                for (kind, pids) in runningPIDs where !active.contains(kind) {
                    if matchesMediaAssertion(
                        kindBundleID: kind.bundleIdentifier,
                        browserPIDs: pids,
                        ownerPID: ownerPID,
                        assertionType: type,
                        assertionName: name
                    ) {
                        active.insert(kind)
                    }
                }
            }
        }

        return active
    }

    nonisolated static func matchesMediaAssertion(
        kindBundleID: String,
        browserPIDs: Set<Int32>,
        ownerPID: Int32,
        assertionType: String,
        assertionName: String
    ) -> Bool {
        guard relevantTypes.contains(assertionType) else { return false }
        let lowerName = assertionName.lowercased()
        let hasMediaKeyword = mediaKeywords.contains { lowerName.contains($0) }

        if browserPIDs.contains(ownerPID) && (assertionType == "PreventUserIdleDisplaySleep" || hasMediaKeyword) {
            return true
        }
        if lowerName.contains(kindBundleID.lowercased()) && hasMediaKeyword {
            return true
        }
        return false
    }
}
