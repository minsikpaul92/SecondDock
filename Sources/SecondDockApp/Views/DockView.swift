import AppKit
import SecondDockCore
import SwiftUI

struct DockView: View {
    var viewModel: DockViewModel
    let iconCache: IconCache
    let onHoverItem: (DockItem?, CGRect?) -> Void
    let onOpenItem: (DockItem) -> Void
    let onQuitItem: (DockItem) -> Void
    let onForceQuitItem: (DockItem) -> Void
    let onRevealInFinder: (DockItem) -> Void
    let onEmptyTrash: () -> Void
    let onSyncNow: () -> Void
    let onResetPosition: () -> Void
    let onToggleWindowReservation: () -> Void
    let onRequestAccessibility: () -> Void
    let onQuitSecondDock: () -> Void

    var body: some View {
        let metrics = viewModel.metrics
        let edge = viewModel.edge
        let snapshot = viewModel.snapshot

        Group {
            if edge.isHorizontal {
                HStack(alignment: .center, spacing: metrics.itemSpacing) {
                    dockContents(snapshot: snapshot, edge: edge, metrics: metrics)
                }
                .padding(.horizontal, metrics.primaryPadding)
                .padding(.vertical, metrics.crossPadding)
            } else {
                VStack(alignment: .center, spacing: metrics.itemSpacing) {
                    dockContents(snapshot: snapshot, edge: edge, metrics: metrics)
                }
                .padding(.vertical, metrics.primaryPadding)
                .padding(.horizontal, metrics.crossPadding)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
        .contextMenu {
            Text(viewModel.statusText)
            Divider()
            Button("지금 Dock 동기화") {
                onSyncNow()
            }
            Button("위치 초기화") {
                onResetPosition()
            }
            if viewModel.hasAccessibilityPermission {
                Button {
                    onToggleWindowReservation()
                } label: {
                    if viewModel.isWindowReservationEnabled {
                        Label("창 최대화 시 Dock 가림 방지", systemImage: "checkmark")
                    } else {
                        Text("창 최대화 시 Dock 가림 방지")
                    }
                }
            } else {
                Button("창 가림 방지 켜기 (접근성 권한 필요)") {
                    onRequestAccessibility()
                }
            }
            Divider()
            Button("SecondDock 종료") {
                onQuitSecondDock()
            }
        }
    }

    @ViewBuilder
    private func dockContents(
        snapshot: DockSnapshot,
        edge: DockEdge,
        metrics: DockLayoutMetrics
    ) -> some View {
        DragGripView(isHorizontal: edge.isHorizontal, length: metrics.handleLength)

        ForEach(snapshot.persistentApps) { item in
            itemView(for: item, edge: edge, metrics: metrics)
        }

        if !snapshot.runningOnlyApps.isEmpty {
            if !snapshot.persistentApps.isEmpty {
                DockDividerView(isHorizontal: edge.isHorizontal, iconSize: metrics.effectiveIconSize)
            }
            ForEach(snapshot.runningOnlyApps) { item in
                itemView(for: item, edge: edge, metrics: metrics)
            }
        }

        if !snapshot.persistentApps.isEmpty || !snapshot.runningOnlyApps.isEmpty {
            DockDividerView(isHorizontal: edge.isHorizontal, iconSize: metrics.effectiveIconSize)
        }

        ForEach(snapshot.persistentOthers) { item in
            itemView(for: item, edge: edge, metrics: metrics)
        }

        itemView(for: snapshot.trash, edge: edge, metrics: metrics)
    }

    private func itemView(
        for item: DockItem,
        edge: DockEdge,
        metrics: DockLayoutMetrics
    ) -> some View {
        DockItemView(
            item: item,
            icon: iconCache.icon(for: item),
            edge: edge,
            iconSize: metrics.effectiveIconSize,
            dotAllowance: metrics.dotAllowance,
            onHover: { hovering, rect in
                onHoverItem(hovering ? item : nil, rect)
            },
            onOpen: { onOpenItem(item) },
            onQuit: { onQuitItem(item) },
            onForceQuit: { onForceQuitItem(item) },
            onRevealInFinder: { onRevealInFinder(item) },
            onEmptyTrash: onEmptyTrash
        )
    }
}

private struct DockDividerView: View {
    let isHorizontal: Bool
    let iconSize: CGFloat

    var body: some View {
        Group {
            if isHorizontal {
                Rectangle()
                    .fill(Color.primary.opacity(0.22))
                    .frame(width: 1, height: max(18, iconSize * 0.72))
                    .padding(.horizontal, 5)
            } else {
                Rectangle()
                    .fill(Color.primary.opacity(0.22))
                    .frame(width: max(18, iconSize * 0.72), height: 1)
                    .padding(.vertical, 5)
            }
        }
    }
}

private struct DragGripView: View {
    let isHorizontal: Bool
    let length: CGFloat

    var body: some View {
        let columns = isHorizontal ? 2 : 3
        let rows = isHorizontal ? 3 : 2
        VStack(spacing: 3) {
            ForEach(0..<rows, id: \.self) { _ in
                HStack(spacing: 3) {
                    ForEach(0..<columns, id: \.self) { _ in
                        Circle()
                            .fill(Color.primary.opacity(0.35))
                            .frame(width: 3, height: 3)
                    }
                }
            }
        }
        .frame(
            width: isHorizontal ? length : nil,
            height: isHorizontal ? nil : length
        )
        .contentShape(Rectangle())
        .onHover { hovering in
            if hovering {
                NSCursor.openHand.set()
            } else {
                NSCursor.arrow.set()
            }
        }
    }
}
