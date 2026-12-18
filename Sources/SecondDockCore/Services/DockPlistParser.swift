import Foundation

public struct RunningAppInfo: Equatable, Sendable {
    public let bundleIdentifier: String?
    public let name: String
    public let bundleURL: URL?
    public let processIdentifier: Int32

    public init(
        bundleIdentifier: String?,
        name: String,
        bundleURL: URL?,
        processIdentifier: Int32
    ) {
        self.bundleIdentifier = bundleIdentifier
        self.name = name
        self.bundleURL = bundleURL
        self.processIdentifier = processIdentifier
    }
}

public enum DockPlistError: Error, Equatable {
    case invalidPropertyList
}

public enum DockPlistParser {
    public static let finderBundleID = "com.apple.finder"
    public static let selfBundleID = "com.seconddock.app"
    public static let finderDefaultURL = URL(fileURLWithPath: "/System/Library/CoreServices/Finder.app")

    public static func parseOrientation(plistData: Data) -> DockEdge {
        guard
            let dict = try? PropertyListSerialization.propertyList(from: plistData, options: [], format: nil) as? [String: Any]
        else {
            return .bottom
        }
        return parseOrientation(dictionary: dict)
    }

    public static func parseOrientation(dictionary root: [String: Any]) -> DockEdge {
        guard let orientation = root["orientation"] as? String else {
            return .bottom
        }
        switch orientation.lowercased() {
        case "left": return .left
        case "right": return .right
        case "top": return .top
        default: return .bottom
        }
    }

    public static func parse(
        plistData: Data,
        runningApps: [RunningAppInfo],
        trashURL: URL,
        fileExists: (String) -> Bool = { FileManager.default.fileExists(atPath: $0) },
        resolveBundleURL: (String) -> URL?
    ) throws -> DockSnapshot {
        guard let root = try PropertyListSerialization.propertyList(from: plistData, options: [], format: nil) as? [String: Any] else {
            throw DockPlistError.invalidPropertyList
        }
        return parse(
            dictionary: root,
            runningApps: runningApps,
            trashURL: trashURL,
            fileExists: fileExists,
            resolveBundleURL: resolveBundleURL
        )
    }

    public static func parse(
        dictionary root: [String: Any],
        runningApps: [RunningAppInfo],
        trashURL: URL,
        fileExists: (String) -> Bool = { FileManager.default.fileExists(atPath: $0) },
        resolveBundleURL: (String) -> URL?
    ) -> DockSnapshot {

        let runningByBundleID: Set<String> = Set(
            runningApps.compactMap { $0.bundleIdentifier?.lowercased() }
        )
        let runningByPath: Set<String> = Set(
            runningApps.compactMap { $0.bundleURL?.standardizedFileURL.path }
        )

        var persistentApps: [DockItem] = []
        var seenBundleIDs: Set<String> = []
        var seenPaths: Set<String> = []

        if let rawApps = root["persistent-apps"] as? [[String: Any]] {
            for entry in rawApps {
                if let tileType = entry["tile-type"] as? String, tileType.contains("spacer") {
                    continue
                }
                guard let tileData = entry["tile-data"] as? [String: Any] else { continue }
                guard let item = parseAppTile(
                    tileData: tileData,
                    runningByBundleID: runningByBundleID,
                    runningByPath: runningByPath,
                    fileExists: fileExists,
                    resolveBundleURL: resolveBundleURL
                ) else {
                    continue
                }
                persistentApps.append(item)
                if let bid = item.bundleIdentifier?.lowercased() {
                    seenBundleIDs.insert(bid)
                }
                seenPaths.insert(item.url.standardizedFileURL.path)
            }
        }

        // Prepend Finder if not explicitly listed in com.apple.dock.plist
        if !seenBundleIDs.contains(finderBundleID) {
            let finderURL = resolveBundleURL(finderBundleID) ?? finderDefaultURL
            let finderItem = DockItem(
                id: finderBundleID,
                name: "Finder",
                url: finderURL,
                bundleIdentifier: finderBundleID,
                kind: .persistentApp,
                isRunning: true,
                isWebURL: false
            )
            persistentApps.insert(finderItem, at: 0)
            seenBundleIDs.insert(finderBundleID)
            seenPaths.insert(finderURL.standardizedFileURL.path)
        }

        // Running-only apps (not pinned in persistent-apps)
        var runningOnlyApps: [DockItem] = []
        var seenRunningOnlyIDs: Set<String> = []
        for app in runningApps {
            let normalizedBundleID = app.bundleIdentifier?.lowercased()
            if normalizedBundleID == selfBundleID || normalizedBundleID == finderBundleID {
                continue
            }
            if let bid = normalizedBundleID, seenBundleIDs.contains(bid) {
                continue
            }
            if let path = app.bundleURL?.standardizedFileURL.path, seenPaths.contains(path) {
                continue
            }
            guard let url = app.bundleURL ?? normalizedBundleID.flatMap(resolveBundleURL) else {
                continue
            }
            let dedupKey = normalizedBundleID ?? url.standardizedFileURL.path
            guard !seenRunningOnlyIDs.contains(dedupKey) else { continue }
            seenRunningOnlyIDs.insert(dedupKey)

            runningOnlyApps.append(
                DockItem(
                    id: "running.\(dedupKey)",
                    name: app.name,
                    url: url,
                    bundleIdentifier: app.bundleIdentifier,
                    kind: .runningOnlyApp,
                    isRunning: true,
                    isWebURL: false
                )
            )
        }

        // Persistent others (folders, files, URLs)
        var persistentOthers: [DockItem] = []
        if let rawOthers = root["persistent-others"] as? [[String: Any]] {
            for (index, entry) in rawOthers.enumerated() {
                if let tileType = entry["tile-type"] as? String, tileType.contains("spacer") {
                    continue
                }
                guard let tileData = entry["tile-data"] as? [String: Any] else { continue }
                if let otherItem = parseOtherTile(tileData: tileData, index: index, fileExists: fileExists) {
                    persistentOthers.append(otherItem)
                }
            }
        }

        let trashItem = DockItem(
            id: "system.trash",
            name: "휴지통",
            url: trashURL,
            bundleIdentifier: nil,
            kind: .trash,
            isRunning: false,
            isWebURL: false
        )

        return DockSnapshot(
            persistentApps: persistentApps,
            runningOnlyApps: runningOnlyApps,
            persistentOthers: persistentOthers,
            trash: trashItem
        )
    }

    private static func parseAppTile(
        tileData: [String: Any],
        runningByBundleID: Set<String>,
        runningByPath: Set<String>,
        fileExists: (String) -> Bool,
        resolveBundleURL: (String) -> URL?
    ) -> DockItem? {
        let bundleID = tileData["bundle-identifier"] as? String
        let label = (tileData["file-label"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)

        let rawURLString = (tileData["file-data"] as? [String: Any])?["_CFURLString"] as? String
        var resolvedURL = rawURLString.flatMap(parseFileURL)

        if let currentURL = resolvedURL, !fileExists(currentURL.path), let bundleID, let fallback = resolveBundleURL(bundleID) {
            resolvedURL = fallback
        } else if resolvedURL == nil, let bundleID {
            resolvedURL = resolveBundleURL(bundleID)
        }

        guard let finalURL = resolvedURL else {
            return nil
        }

        let displayName: String
        if let label, !label.isEmpty {
            displayName = label
        } else {
            displayName = finalURL.deletingPathExtension().lastPathComponent
        }

        let normalizedBundleID = bundleID?.lowercased()
        let isRunning = (normalizedBundleID != nil && runningByBundleID.contains(normalizedBundleID!))
            || runningByPath.contains(finalURL.standardizedFileURL.path)

        let id = bundleID ?? finalURL.standardizedFileURL.path
        return DockItem(
            id: "app.\(id)",
            name: displayName,
            url: finalURL,
            bundleIdentifier: bundleID,
            kind: .persistentApp,
            isRunning: isRunning,
            isWebURL: false
        )
    }

    private static func parseOtherTile(
        tileData: [String: Any],
        index: Int,
        fileExists: (String) -> Bool
    ) -> DockItem? {
        let label = (tileData["file-label"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)

        if let fileData = tileData["file-data"] as? [String: Any],
           let rawString = fileData["_CFURLString"] as? String,
           let url = parseFileURL(rawString) {
            guard fileExists(url.path) else { return nil }
            let name = (label?.isEmpty == false ? label! : url.lastPathComponent)
            return DockItem(
                id: "other.\(url.standardizedFileURL.path)",
                name: name,
                url: url,
                bundleIdentifier: nil,
                kind: .persistentOther,
                isRunning: false,
                isWebURL: false
            )
        }

        if let urlData = tileData["url"] as? [String: Any],
           let rawURL = urlData["_CFURLString"] as? String,
           let url = URL(string: rawURL) {
            let name = (label?.isEmpty == false ? label! : (url.host ?? rawURL))
            return DockItem(
                id: "other.url.\(index).\(url.absoluteString)",
                name: name,
                url: url,
                bundleIdentifier: nil,
                kind: .persistentOther,
                isRunning: false,
                isWebURL: true
            )
        }

        return nil
    }

    public static func parseFileURL(_ raw: String) -> URL? {
        if raw.hasPrefix("file://") {
            if let url = URL(string: raw) {
                return standardizedWithoutTrailingSlash(url)
            }
            if let encoded = raw.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
               let url = URL(string: encoded) {
                return standardizedWithoutTrailingSlash(url)
            }
            let stripped = String(raw.dropFirst("file://".count)).removingPercentEncoding ?? String(raw.dropFirst("file://".count))
            return URL(fileURLWithPath: stripped).standardizedFileURL
        }
        return URL(fileURLWithPath: raw).standardizedFileURL
    }

    private static func standardizedWithoutTrailingSlash(_ url: URL) -> URL {
        let path = url.path
        if path.count > 1 && path.hasSuffix("/") {
            return URL(fileURLWithPath: String(path.dropLast())).standardizedFileURL
        }
        return url.standardizedFileURL
    }
}
