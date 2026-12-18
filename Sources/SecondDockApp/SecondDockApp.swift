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

        if vm.hasAccessibilityPermission {
            Button {
                displayManager.toggleWindowReservation()
            } label: {
                if vm.isWindowReservationEnabled {
                    Label("창 최대화 시 Dock 가림 방지", systemImage: "checkmark")
                } else {
                    Text("창 최대화 시 Dock 가림 방지")
                }
            }
        } else {
            Button("창 가림 방지 켜기 (접근성 권한 필요)") {
                displayManager.requestAccessibilityPermission()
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
