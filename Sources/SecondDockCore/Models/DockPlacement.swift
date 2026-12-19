import CoreGraphics
import Foundation

public enum DockEdge: String, Codable, CaseIterable, Equatable, Hashable, Sendable {
    case top
    case bottom
    case left
    case right

    public var isHorizontal: Bool {
        self == .top || self == .bottom
    }

    public var displayNameKorean: String {
        switch self {
        case .top: return "상단"
        case .bottom: return "하단"
        case .left: return "왼쪽"
        case .right: return "오른쪽"
        }
    }
}

public struct DockAnchor: Codable, Equatable, Hashable, Sendable {
    public let displayUUID: String
    public let edge: DockEdge

    public init(displayUUID: String, edge: DockEdge) {
        self.displayUUID = displayUUID
        self.edge = edge
    }
}

public struct SavedDockPreference: Codable, Equatable, Hashable, Sendable {
    public let displayUUID: String
    public let hardwareID: String?
    public let localizedName: String?
    public let isBuiltin: Bool?
    public let edge: DockEdge

    public init(
        displayUUID: String,
        hardwareID: String? = nil,
        localizedName: String? = nil,
        isBuiltin: Bool? = nil,
        edge: DockEdge
    ) {
        self.displayUUID = displayUUID
        self.hardwareID = hardwareID
        self.localizedName = localizedName
        self.isBuiltin = isBuiltin
        self.edge = edge
    }

    public init(anchor: DockAnchor, screen: ScreenDescriptor? = nil) {
        self.displayUUID = anchor.displayUUID
        self.hardwareID = screen?.hardwareID
        self.localizedName = screen?.localizedName
        self.isBuiltin = screen?.isBuiltin
        self.edge = anchor.edge
    }
}

public enum WindowOverlapProtectionMode: String, CaseIterable, Codable, Sendable {
    case rectangleGapSync
    case accessibilityClamp
    case off

    public var displayNameKorean: String {
        switch self {
        case .rectangleGapSync: return "Rectangle 여백 자동 연동 (추천)"
        case .accessibilityClamp: return "접근성 강제 축소"
        case .off: return "끄기"
        }
    }
}

public struct RectangleGapConfig: Equatable, Sendable {
    public let top: Int
    public let bottom: Int
    public let left: Int
    public let right: Int
    public let mainScreenOnly: Bool

    public init(top: Int, bottom: Int, left: Int, right: Int, mainScreenOnly: Bool) {
        self.top = top
        self.bottom = bottom
        self.left = left
        self.right = right
        self.mainScreenOnly = mainScreenOnly
    }

    /// Computes Rectangle edge gaps when SecondDock is anchored on the primary/main display.
    /// Returns `nil` for secondary displays or non-positive thickness because Rectangle free only
    /// scopes gaps via `screenEdgeGapsOnMainScreenOnly`.
    public static func compute(
        screen: ScreenDescriptor,
        edge: DockEdge,
        reservedThickness: CGFloat
    ) -> RectangleGapConfig? {
        guard screen.isMainDisplay, reservedThickness > 0 else { return nil }
        let gap = Int(ceil(reservedThickness))
        switch edge {
        case .top:
            return RectangleGapConfig(top: gap, bottom: 0, left: 0, right: 0, mainScreenOnly: true)
        case .bottom:
            return RectangleGapConfig(top: 0, bottom: gap, left: 0, right: 0, mainScreenOnly: true)
        case .left:
            return RectangleGapConfig(top: 0, bottom: 0, left: gap, right: 0, mainScreenOnly: true)
        case .right:
            return RectangleGapConfig(top: 0, bottom: 0, left: 0, right: gap, mainScreenOnly: true)
        }
    }
}

public struct ScreenDescriptor: Equatable, Sendable {
    public let displayUUID: String
    public let localizedName: String
    public let isBuiltin: Bool
    public let frame: CGRect
    public let visibleFrame: CGRect
    public let hardwareID: String?
    public let isMainDisplay: Bool

    public init(
        displayUUID: String,
        localizedName: String,
        isBuiltin: Bool,
        frame: CGRect,
        visibleFrame: CGRect,
        hardwareID: String? = nil,
        isMainDisplay: Bool = false
    ) {
        self.displayUUID = displayUUID
        self.localizedName = localizedName
        self.isBuiltin = isBuiltin
        self.frame = frame
        self.visibleFrame = visibleFrame
        self.hardwareID = hardwareID
        self.isMainDisplay = isMainDisplay
    }
}

public enum DockIconSizePreset: String, CaseIterable, Codable, Sendable {
    case small
    case medium
    case large

    public var pointSize: CGFloat {
        switch self {
        case .small: return 28
        case .medium: return 36
        case .large: return 48
        }
    }

    public var displayNameKorean: String {
        switch self {
        case .small: return "작게 (28pt)"
        case .medium: return "보통 (36pt)"
        case .large: return "크게 (48pt)"
        }
    }
}

public struct DockLayoutMetrics: Equatable, Sendable {
    public static let minCustomIconSize: CGFloat = 22
    public static let maxCustomIconSize: CGFloat = 64
    public static let defaultCustomIconSize: CGFloat = 36

    public let effectiveIconSize: CGFloat
    public let itemSpacing: CGFloat
    public let primaryPadding: CGFloat
    public let crossPadding: CGFloat
    public let dotAllowance: CGFloat
    public let handleLength: CGFloat
    public let dividerThickness: CGFloat
    public let contentSize: CGSize

    public var padding: CGFloat { primaryPadding }

    public init(
        effectiveIconSize: CGFloat,
        itemSpacing: CGFloat,
        primaryPadding: CGFloat,
        crossPadding: CGFloat,
        dotAllowance: CGFloat,
        handleLength: CGFloat,
        dividerThickness: CGFloat,
        contentSize: CGSize
    ) {
        self.effectiveIconSize = effectiveIconSize
        self.itemSpacing = itemSpacing
        self.primaryPadding = primaryPadding
        self.crossPadding = crossPadding
        self.dotAllowance = dotAllowance
        self.handleLength = handleLength
        self.dividerThickness = dividerThickness
        self.contentSize = contentSize
    }

    /// Total space reserved along the screen edge (Dock thickness + inner/outer margins).
    public func reservedThickness(margin: CGFloat = 6) -> CGFloat {
        let thickness = contentSize.width < contentSize.height ? contentSize.width : contentSize.height
        return thickness + (margin * 2)
    }

    /// Computes slim Dock dimensions that fit cleanly inside the target screen edge without clipping.
    public static func compute(
        edge: DockEdge,
        availableLength: CGFloat,
        itemCount: Int,
        dividerCount: Int,
        preferredIconSize: CGFloat
    ) -> DockLayoutMetrics {
        let count = max(1, itemCount)
        let primaryPadding: CGFloat = 8
        let crossPadding: CGFloat = 5
        let dotAllowance: CGFloat = 5
        let handleLength: CGFloat = 16
        let dividerThickness: CGFloat = 11
        let minIconSize: CGFloat = 18
        let minSpacing: CGFloat = 2
        let baseSpacing: CGFloat = 5

        let clampedPreferred = min(max(preferredIconSize, minIconSize), maxCustomIconSize)

        let childCount = 1 + count + dividerCount
        let gapCount = CGFloat(max(0, childCount - 1))
        let fixedOverhead = (primaryPadding * 2) + handleLength + (CGFloat(dividerCount) * dividerThickness)
        let safeAvailable = max(120, availableLength)

        let desiredPrimary = fixedOverhead + (CGFloat(count) * clampedPreferred) + (gapCount * baseSpacing)
        var effectiveIconSize = clampedPreferred
        var itemSpacing = baseSpacing

        if desiredPrimary > safeAvailable {
            let maxBudgetForItemsAndGaps = max(20, safeAvailable - fixedOverhead)
            let budgetWithMinSpacing = maxBudgetForItemsAndGaps - (gapCount * minSpacing)
            let candidateIcon = floor(budgetWithMinSpacing / CGFloat(count))
            if candidateIcon >= minIconSize {
                effectiveIconSize = min(clampedPreferred, candidateIcon)
                let remainingForGaps = max(0, maxBudgetForItemsAndGaps - (CGFloat(count) * effectiveIconSize))
                itemSpacing = gapCount > 0 ? min(baseSpacing, max(minSpacing, floor(remainingForGaps / gapCount))) : baseSpacing
            } else {
                effectiveIconSize = minIconSize
                itemSpacing = minSpacing
            }
        }

        let primaryLength = min(
            safeAvailable,
            fixedOverhead + (CGFloat(count) * effectiveIconSize) + (gapCount * itemSpacing)
        )
        let crossLength = effectiveIconSize + dotAllowance + (crossPadding * 2)

        let contentSize = edge.isHorizontal
            ? CGSize(width: ceil(primaryLength), height: ceil(crossLength))
            : CGSize(width: ceil(crossLength), height: ceil(primaryLength))

        return DockLayoutMetrics(
            effectiveIconSize: effectiveIconSize,
            itemSpacing: itemSpacing,
            primaryPadding: primaryPadding,
            crossPadding: crossPadding,
            dotAllowance: dotAllowance,
            handleLength: handleLength,
            dividerThickness: dividerThickness,
            contentSize: contentSize
        )
    }
}
