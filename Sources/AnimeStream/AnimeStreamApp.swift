import AppKit
import SwiftUI

@main
struct AnimeStreamApp: App {
    @StateObject private var vm = AppViewModel()

    init() {
        NSApplication.shared.setActivationPolicy(.regular)
        DispatchQueue.main.async {
            NSApplication.shared.activate(ignoringOtherApps: true)
        }
    }

    var body: some Scene {
        WindowGroup {
            ContentView(vm: vm)
                .toolbar(.hidden, for: .windowToolbar)
                .task {
                    configureWindows()
                    await vm.startServer()
                }
                .onReceive(NotificationCenter.default.publisher(for: NSWindow.didEnterFullScreenNotification)) { _ in
                    configureWindows()
                }
                .onReceive(NotificationCenter.default.publisher(for: NSWindow.didExitFullScreenNotification)) { _ in
                    configureWindows()
                }
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in
                    vm.shutdown()
                }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1020, height: 660)
    }

    // убираем системную серую полосу titlebar/toolbar в обычном и полноэкранном режиме
    private func configureWindows() {
        for window in NSApp.windows {
            window.titlebarAppearsTransparent = true
            window.titleVisibility = .hidden
            window.toolbar?.isVisible = false
            window.backgroundColor = NSColor(AppPalette.canvas)
        }
    }
}
