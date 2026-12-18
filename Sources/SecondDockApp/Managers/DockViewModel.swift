import Foundation
import Observation
import SecondDockCore

@MainActor
@Observable
final class DockViewModel {
    var snapshot: DockSnapshot
    var edge: DockEdge = .bottom
    var metrics: DockLayoutMetrics
    var customIconSize: CGFloat
    var isDragging: Bool = false
    var isActive: Bool = false
    var statusText: String = "초기화 중..."
    var currentAnchor: DockAnchor?
    var forbiddenAnchor: DockAnchor?
    var isWindowReservationEnabled: Bool = true
    var hasAccessibilityPermission: Bool = false

    init(
        trashURL: URL,
        customIconSize: CGFloat = DockLayoutMetrics.defaultCustomIconSize
    ) {
        self.snapshot = DockSnapshot.empty(trashURL: trashURL)
        self.customIconSize = customIconSize
        self.metrics = DockLayoutMetrics.compute(
            edge: .bottom,
            availableLength: 1200,
            itemCount: 1,
            dividerCount: 0,
            preferredIconSize: customIconSize
        )
    }
}
