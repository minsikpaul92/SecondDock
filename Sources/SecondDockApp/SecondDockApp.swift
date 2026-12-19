import AppKit
import SecondDockCore
import ServiceManagement
import SwiftUI

@main
struct SecondDockApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        MenuBarExtra("SecondDock", systemImage: "dock.rectangle") {
            MenuBarContentView(displayManager: appDelegate.displayManager)
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let displayManager = DisplayManager()

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        displayManager.refreshDisplaysAndLayout()
    }

    func applicationWillTerminate(_ notification: Notification) {
        displayManager.shutdown()
    }
}

private struct MenuBarContentView: View {
    let displayManager: DisplayManager
    @State private var launchAtLoginEnabled = (SMAppService.mainApp.status == .enabled)

    var body: some View {
        let vm = displayManager.viewModel

        Text(vm.statusText)
            .font(.caption)

        if vm.hasMultipleScreens {
            Button(vm.isActive ? "SecondDock 일시 숨김" : "SecondDock 표시") {
                displayManager.toggleManualPause()
            }
        }

        Divider()

        Menu("아이콘 크기 (\(Int(vm.customIconSize.rounded()))pt)") {
            ForEach(DockIconSizePreset.allCases, id: \.self) { preset in
                Button {
                    displayManager.setIconSizePreset(preset)
                } label: {
                    if abs(vm.customIconSize - preset.pointSize) < 0.5 {
                        Label(preset.displayNameKorean, systemImage: "checkmark")
                    } else {
                        Text(preset.displayNameKorean)
                    }
                }
            }
            Divider()
            Text("Dock 안쪽 모서리를 드래그해 자유롭게 크기 조절")
        }

        Menu("창 가림 방지") {
            ForEach(WindowOverlapProtectionMode.allCases, id: \.self) { mode in
                let labelText: String = {
                    switch mode {
                    case .rectangleGapSync:
                        return vm.isRectangleInstalled ? mode.displayNameKorean : "Rectangle 여백 자동 연동 (미설치)"
                    case .accessibilityClamp:
                        return vm.hasAccessibilityPermission ? mode.displayNameKorean : "접근성 강제 축소 (권한 필요)"
                    case .off:
                        return mode.displayNameKorean
                    }
                }()

                Button {
                    displayManager.setOverlapProtectionMode(mode)
                } label: {
                    if vm.overlapProtectionMode == mode {
                        Label(labelText, systemImage: "checkmark")
                    } else {
                        Text(labelText)
                    }
                }
                .disabled(mode == .rectangleGapSync && !vm.isRectangleInstalled)
            }

            if vm.overlapProtectionMode == .rectangleGapSync && vm.isActive && !vm.isOnMainDisplay {
                Divider()
                Text("주 모니터 배치 시 자동 여백 적용")
            }
        }

        Button("위치 초기화") {
            displayManager.resetPosition()
        }
        .disabled(!vm.isActive)

        Button("지금 Dock 동기화") {
            displayManager.syncNow()
        }
        .disabled(!vm.isActive)

        Button {
            displayManager.setAutoShowOnDualMonitor(!vm.autoShowOnDualMonitor)
        } label: {
            if vm.autoShowOnDualMonitor {
                Label("듀얼 모니터 연결 시 자동 표시", systemImage: "checkmark")
            } else {
                Text("듀얼 모니터 연결 시 자동 표시")
            }
        }

        Button {
            toggleLaunchAtLogin()
        } label: {
            if launchAtLoginEnabled {
                Label("로그인 시 자동 실행", systemImage: "checkmark")
            } else {
                Text("로그인 시 자동 실행")
            }
        }

        Divider()

        Button("종료") {
            NSApp.terminate(nil)
        }
        .onAppear {
            displayManager.refreshPermissionStatus()
        }
    }

    private func toggleLaunchAtLogin() {
        do {
            if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
            } else {
                try SMAppService.mainApp.register()
            }
        } catch {
            // Keep UI responsive even if not yet placed in /Applications
        }
        launchAtLoginEnabled = (SMAppService.mainApp.status == .enabled)
    }
}
