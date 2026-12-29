import SwiftUI

@main
struct AnimeStreamApp: App {
    @StateObject private var vm = AppViewModel()

    var body: some Scene {
        WindowGroup {
            ContentView(vm: vm)
                .preferredColorScheme(vm.preferredColorScheme)
                .task {
                    await vm.startServer()
                }
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in
                    vm.shutdown()
                }
        }
        .defaultSize(width: 960, height: 620)
    }
}
