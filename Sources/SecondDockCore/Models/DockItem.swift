import Foundation

public enum DockItemKind: String, Sendable, Equatable, Hashable {
    case persistentApp
    case runningOnlyApp
    case persistentOther
    case trash
}

public struct DockItem: Identifiable, Equatable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let url: URL
    public let bundleIdentifier: String?
    public let kind: DockItemKind
    public var isRunning: Bool
    public var isWebURL: Bool

    public init(
        id: String,
        name: String,
        url: URL,
        bundleIdentifier: String?,
        kind: DockItemKind,
        isRunning: Bool = false,
        isWebURL: Bool = false
    ) {
        self.id = id
        self.name = name
        self.url = url
        self.bundleIdentifier = bundleIdentifier
        self.kind = kind
        self.isRunning = isRunning
        self.isWebURL = isWebURL
    }
}

public struct DockSnapshot: Equatable, Sendable {
    public let persistentApps: [DockItem]
    public let runningOnlyApps: [DockItem]
    public let persistentOthers: [DockItem]
    public let trash: DockItem

    public init(
        persistentApps: [DockItem],
        runningOnlyApps: [DockItem],
        persistentOthers: [DockItem],
        trash: DockItem
    ) {
        self.persistentApps = persistentApps
        self.runningOnlyApps = runningOnlyApps
        self.persistentOthers = persistentOthers
        self.trash = trash
    }

    public var totalItemCount: Int {
        persistentApps.count + runningOnlyApps.count + persistentOthers.count + 1
    }

    /// Dividers placed between adjacent non-empty sections, matching macOS Dock.
    public var dividerCount: Int {
        var count = 0
        let hasApps = !persistentApps.isEmpty
        let hasRunningOnly = !runningOnlyApps.isEmpty
        let hasRightSection = true // trash is always present

        if hasApps && hasRunningOnly {
            count += 1
        }
        if (hasApps || hasRunningOnly) && hasRightSection {
            count += 1
        }
        return count
    }

    public static func empty(trashURL: URL) -> DockSnapshot {
        DockSnapshot(
            persistentApps: [],
            runningOnlyApps: [],
            persistentOthers: [],
            trash: DockItem(
                id: "system.trash",
                name: "휴지통",
                url: trashURL,
                bundleIdentifier: nil,
                kind: .trash,
                isRunning: false,
                isWebURL: false
            )
        )
    }
}
