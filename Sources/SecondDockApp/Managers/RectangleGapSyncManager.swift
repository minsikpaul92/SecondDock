import AppKit
import CoreFoundation
import Foundation
import OSLog
import SecondDockCore

private let log = Logger(subsystem: "com.seconddock.app", category: "rectangle-sync")

@MainActor
final class RectangleGapSyncManager {
    static let rectangleBundleID = "com.knollsoft.Rectangle"
    private static let domain = rectangleBundleID as CFString
    private static let backupDefaultsKey = "seconddock.rectangleGapBackup"

    private static let keyTop = "screenEdgeGapTop" as CFString
    private static let keyBottom = "screenEdgeGapBottom" as CFString
    private static let keyLeft = "screenEdgeGapLeft" as CFString
    private static let keyRight = "screenEdgeGapRight" as CFString
    private static let keyMainScreenOnly = "screenEdgeGapsOnMainScreenOnly" as CFString

    private struct GapBackup: Codable, Equatable {
        let top: Double?
        let bottom: Double?
        let left: Double?
        let right: Double?
        let mainScreenOnly: Bool?
    }

    private(set) var lastAppliedConfig: RectangleGapConfig?
    private var restartWorkItem: DispatchWorkItem?
    private var pollWorkItem: DispatchWorkItem?

    deinit {
        restartWorkItem?.cancel()
        pollWorkItem?.cancel()
    }

    static func isRectangleInstalled() -> Bool {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: rectangleBundleID) != nil
    }

    func apply(config: RectangleGapConfig?) {
        guard let config else {
            restoreIfNeeded(isShuttingDown: false)
            return
        }
        guard Self.isRectangleInstalled() else {
            log.debug("Rectangle not installed; skipping gap sync")
            return
        }

        CFPreferencesSynchronize(Self.domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)

        let backup: GapBackup
        if let existing = loadBackup() {
            backup = existing
        } else {
            let captured = GapBackup(
                top: readDoublePreference(Self.keyTop),
                bottom: readDoublePreference(Self.keyBottom),
                left: readDoublePreference(Self.keyLeft),
                right: readDoublePreference(Self.keyRight),
                mainScreenOnly: readBoolPreference(Self.keyMainScreenOnly)
            )
            saveBackup(captured)
            backup = captured
            log.notice("captured original Rectangle gap backup: \(String(describing: captured), privacy: .public)")
        }

        let desiredTop: Double? = config.top > 0 ? Double(max(config.top, Int(backup.top ?? 0))) : backup.top
        let desiredBottom: Double? = config.bottom > 0 ? Double(max(config.bottom, Int(backup.bottom ?? 0))) : backup.bottom
        let desiredLeft: Double? = config.left > 0 ? Double(max(config.left, Int(backup.left ?? 0))) : backup.left
        let desiredRight: Double? = config.right > 0 ? Double(max(config.right, Int(backup.right ?? 0))) : backup.right
        let desiredMainOnly: Bool? = config.mainScreenOnly ? true : backup.mainScreenOnly

        var changed = false
        changed = writeDoubleIfChanged(Self.keyTop, value: desiredTop) || changed
        changed = writeDoubleIfChanged(Self.keyBottom, value: desiredBottom) || changed
        changed = writeDoubleIfChanged(Self.keyLeft, value: desiredLeft) || changed
        changed = writeDoubleIfChanged(Self.keyRight, value: desiredRight) || changed
        changed = writeBoolIfChanged(Self.keyMainScreenOnly, value: desiredMainOnly) || changed

        lastAppliedConfig = config

        if changed {
            CFPreferencesSynchronize(Self.domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
            log.notice("applied Rectangle gaps top=\(desiredTop ?? -1) bottom=\(desiredBottom ?? -1) left=\(desiredLeft ?? -1) right=\(desiredRight ?? -1) mainOnly=\(desiredMainOnly ?? false)")
            scheduleRestartIfRunning()
        }
    }

    func restoreIfNeeded(isShuttingDown: Bool) {
        restartWorkItem?.cancel()
        restartWorkItem = nil
        pollWorkItem?.cancel()
        pollWorkItem = nil
        lastAppliedConfig = nil

        guard let backup = loadBackup() else { return }

        CFPreferencesSynchronize(Self.domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)

        var changed = false
        changed = writeDoubleIfChanged(Self.keyTop, value: backup.top) || changed
        changed = writeDoubleIfChanged(Self.keyBottom, value: backup.bottom) || changed
        changed = writeDoubleIfChanged(Self.keyLeft, value: backup.left) || changed
        changed = writeDoubleIfChanged(Self.keyRight, value: backup.right) || changed
        changed = writeBoolIfChanged(Self.keyMainScreenOnly, value: backup.mainScreenOnly) || changed

        if changed {
            CFPreferencesSynchronize(Self.domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
            log.notice("restored original Rectangle gap settings (shutdown=\(isShuttingDown, privacy: .public))")
        }

        UserDefaults.standard.removeObject(forKey: Self.backupDefaultsKey)

        if changed {
            restartRectangleIfRunning(isShuttingDown: isShuttingDown)
        }
    }

    private func scheduleRestartIfRunning() {
        restartWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in
            self?.restartRectangleIfRunning(isShuttingDown: false)
        }
        restartWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: item)
    }

    private func restartRectangleIfRunning(isShuttingDown: Bool) {
        let runningApps = NSRunningApplication.runningApplications(withBundleIdentifier: Self.rectangleBundleID)
        guard !runningApps.isEmpty,
              let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: Self.rectangleBundleID) else {
            return
        }

        for app in runningApps {
            app.terminate()
        }

        if isShuttingDown {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/bin/sh")
            process.arguments = [
                "-c",
                "for i in 1 2 3 4 5 6 7 8 9 10; do pgrep -x Rectangle >/dev/null || break; sleep 0.1; done; open -g -b \(Self.rectangleBundleID)"
            ]
            do {
                try process.run()
            } catch {
                log.error("failed to schedule detached Rectangle relaunch: \(error.localizedDescription, privacy: .public)")
            }
            return
        }

        pollUntilTerminatedAndRelaunch(apps: runningApps, appURL: appURL, attemptsRemaining: 15)
    }

    private func pollUntilTerminatedAndRelaunch(
        apps: [NSRunningApplication],
        appURL: URL,
        attemptsRemaining: Int
    ) {
        pollWorkItem?.cancel()
        let allTerminated = apps.allSatisfy { $0.isTerminated }
        if allTerminated || attemptsRemaining <= 0 {
            let config = NSWorkspace.OpenConfiguration()
            config.activates = false
            config.hides = false
            NSWorkspace.shared.openApplication(at: appURL, configuration: config) { _, error in
                if let error {
                    log.error("failed to relaunch Rectangle: \(error.localizedDescription, privacy: .public)")
                } else {
                    log.notice("relaunched Rectangle quietly with updated gaps")
                }
            }
            return
        }

        let workItem = DispatchWorkItem { [weak self] in
            self?.pollUntilTerminatedAndRelaunch(
                apps: apps,
                appURL: appURL,
                attemptsRemaining: attemptsRemaining - 1
            )
        }
        pollWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1, execute: workItem)
    }

    private func readDoublePreference(_ key: CFString) -> Double? {
        guard let raw = CFPreferencesCopyValue(key, Self.domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost) else {
            return nil
        }
        if let number = raw as? NSNumber {
            return number.doubleValue
        }
        return nil
    }

    private func readBoolPreference(_ key: CFString) -> Bool? {
        guard let raw = CFPreferencesCopyValue(key, Self.domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost) else {
            return nil
        }
        if let number = raw as? NSNumber {
            return number.boolValue
        }
        return nil
    }

    private func writeDoubleIfChanged(_ key: CFString, value: Double?) -> Bool {
        let current = readDoublePreference(key)
        let same: Bool
        switch (current, value) {
        case (nil, nil):
            same = true
        case let (lhs?, rhs?):
            same = abs(lhs - rhs) < 0.01
        default:
            same = false
        }
        guard !same else { return false }

        if let value {
            CFPreferencesSetValue(
                key,
                NSNumber(value: Int(round(value))),
                Self.domain,
                kCFPreferencesCurrentUser,
                kCFPreferencesAnyHost
            )
        } else {
            CFPreferencesSetValue(
                key,
                nil,
                Self.domain,
                kCFPreferencesCurrentUser,
                kCFPreferencesAnyHost
            )
        }
        return true
    }

    private func writeBoolIfChanged(_ key: CFString, value: Bool?) -> Bool {
        let current = readBoolPreference(key)
        guard current != value else { return false }

        if let value {
            CFPreferencesSetValue(
                key,
                value ? kCFBooleanTrue : kCFBooleanFalse,
                Self.domain,
                kCFPreferencesCurrentUser,
                kCFPreferencesAnyHost
            )
        } else {
            CFPreferencesSetValue(
                key,
                nil,
                Self.domain,
                kCFPreferencesCurrentUser,
                kCFPreferencesAnyHost
            )
        }
        return true
    }

    private func loadBackup() -> GapBackup? {
        guard let data = UserDefaults.standard.data(forKey: Self.backupDefaultsKey) else { return nil }
        return try? JSONDecoder().decode(GapBackup.self, from: data)
    }

    private func saveBackup(_ backup: GapBackup) {
        if let data = try? JSONEncoder().encode(backup) {
            UserDefaults.standard.set(data, forKey: Self.backupDefaultsKey)
        }
    }
}
