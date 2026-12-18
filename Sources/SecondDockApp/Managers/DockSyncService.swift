import AppKit
import Darwin
import Foundation
import SecondDockCore

@MainActor
final class DockSyncService {
    let plistURL: URL
    let trashURL: URL
    let iconCache: IconCache

    private(set) var snapshot: DockSnapshot
    var onSnapshotUpdated: ((DockSnapshot) -> Void)?

    private var isRunning = false
    private var workspaceTokens: [NSObjectProtocol] = []
    private let watcherQueue = DispatchQueue(label: "com.seconddock.plist-watcher", qos: .utility)
    private var fileSource: DispatchSourceFileSystemObject?
    private var dirSource: DispatchSourceFileSystemObject?
    private var debounceWorkItem: DispatchWorkItem?
    private var lastPlistStamp: (mtime: Date?, inode: UInt64?) = (nil, nil)

    init(
        plistURL: URL = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Preferences/com.apple.dock.plist"),
        trashURL: URL = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".Trash"),
        iconCache: IconCache? = nil
    ) {
        self.plistURL = plistURL
        self.trashURL = trashURL
        self.iconCache = iconCache ?? IconCache()
        self.snapshot = DockSnapshot.empty(trashURL: trashURL)
    }

    deinit {
        debounceWorkItem?.cancel()
        fileSource?.cancel()
        dirSource?.cancel()
        let center = NSWorkspace.shared.notificationCenter
        for token in workspaceTokens {
            center.removeObserver(token)
        }
    }

    func start() {
        guard !isRunning else { return }
        isRunning = true

        let center = NSWorkspace.shared.notificationCenter
        let names: [NSNotification.Name] = [
            NSWorkspace.didLaunchApplicationNotification,
            NSWorkspace.didTerminateApplicationNotification,
            NSWorkspace.didActivateApplicationNotification
        ]
        for name in names {
            let token = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.syncNow()
                }
            }
            workspaceTokens.append(token)
        }

        lastPlistStamp = currentPlistStamp()
        attachWatchers()
        syncNow()
    }

    func stop() {
        guard isRunning else { return }
        isRunning = false

        debounceWorkItem?.cancel()
        debounceWorkItem = nil

        fileSource?.cancel()
        fileSource = nil

        dirSource?.cancel()
        dirSource = nil

        let center = NSWorkspace.shared.notificationCenter
        for token in workspaceTokens {
            center.removeObserver(token)
        }
        workspaceTokens.removeAll()

        iconCache.clear()
    }

    func syncNow() {
        let runningApps: [RunningAppInfo] = NSWorkspace.shared.runningApplications.compactMap { app in
            guard app.activationPolicy == .regular else { return nil }
            let name = app.localizedName ?? app.bundleURL?.deletingPathExtension().lastPathComponent ?? "App"
            return RunningAppInfo(
                bundleIdentifier: app.bundleIdentifier,
                name: name,
                bundleURL: app.bundleURL,
                processIdentifier: app.processIdentifier
            )
        }

        let parsed: DockSnapshot?
        if let liveDict = readLiveDockPreferences() {
            parsed = DockPlistParser.parse(
                dictionary: liveDict,
                runningApps: runningApps,
                trashURL: trashURL,
                resolveBundleURL: { bundleID in
                    NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)
                }
            )
        } else if let plistData = try? Data(contentsOf: plistURL) {
            parsed = try? DockPlistParser.parse(
                plistData: plistData,
                runningApps: runningApps,
                trashURL: trashURL,
                resolveBundleURL: { bundleID in
                    NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)
                }
            )
        } else {
            parsed = nil
        }

        guard let parsed else { return }

        iconCache.invalidate(id: parsed.trash.id)
        if parsed != snapshot {
            snapshot = parsed
            onSnapshotUpdated?(parsed)
        }
    }

    private func readLiveDockPreferences() -> [String: Any]? {
        let domain = "com.apple.dock" as CFString
        CFPreferencesAppSynchronize(domain)
        guard let persistentApps = CFPreferencesCopyAppValue("persistent-apps" as CFString, domain) as? [[String: Any]] else {
            return nil
        }
        var dict: [String: Any] = ["persistent-apps": persistentApps]
        if let persistentOthers = CFPreferencesCopyAppValue("persistent-others" as CFString, domain) as? [[String: Any]] {
            dict["persistent-others"] = persistentOthers
        }
        if let orientation = CFPreferencesCopyAppValue("orientation" as CFString, domain) as? String {
            dict["orientation"] = orientation
        }
        return dict
    }

    private func attachWatchers() {
        attachFileWatcher()
        attachDirectoryWatcher()
    }

    private func attachFileWatcher() {
        fileSource?.cancel()
        fileSource = nil

        let fd = open(plistURL.path, O_EVTONLY)
        guard fd >= 0 else { return }

        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fd,
            eventMask: [.write, .rename, .delete, .extend, .attrib, .revoke],
            queue: watcherQueue
        )

        source.setCancelHandler {
            close(fd)
        }

        source.setEventHandler { [weak self, weak source] in
            guard let source else { return }
            let flags = source.data
            let needsReattach = flags.contains(.rename) || flags.contains(.delete) || flags.contains(.revoke)
            Task { @MainActor [weak self] in
                self?.lastPlistStamp = self?.currentPlistStamp() ?? (nil, nil)
                self?.scheduleDebouncedSync(reattachWatcher: needsReattach)
            }
        }

        fileSource = source
        source.resume()
    }

    private func attachDirectoryWatcher() {
        dirSource?.cancel()
        dirSource = nil

        let dirPath = plistURL.deletingLastPathComponent().path
        let fd = open(dirPath, O_EVTONLY)
        guard fd >= 0 else { return }

        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fd,
            eventMask: [.write],
            queue: watcherQueue
        )

        source.setCancelHandler {
            close(fd)
        }

        source.setEventHandler { [weak self] in
            Task { @MainActor [weak self] in
                guard let self, self.isRunning else { return }
                let latest = self.currentPlistStamp()
                if latest.mtime != self.lastPlistStamp.mtime || latest.inode != self.lastPlistStamp.inode {
                    self.lastPlistStamp = latest
                    self.scheduleDebouncedSync(reattachWatcher: true)
                }
            }
        }

        dirSource = source
        source.resume()
    }

    private func currentPlistStamp() -> (mtime: Date?, inode: UInt64?) {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: plistURL.path) else {
            return (nil, nil)
        }
        let mtime = attrs[.modificationDate] as? Date
        let inode = (attrs[.systemFileNumber] as? NSNumber)?.uint64Value
        return (mtime, inode)
    }

    private func scheduleDebouncedSync(reattachWatcher: Bool) {
        guard isRunning else { return }
        debounceWorkItem?.cancel()

        let workItem = DispatchWorkItem { [weak self] in
            guard let self, self.isRunning else { return }
            if reattachWatcher {
                self.attachFileWatcher()
            }
            self.syncNow()
        }
        debounceWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: workItem)
    }
}
