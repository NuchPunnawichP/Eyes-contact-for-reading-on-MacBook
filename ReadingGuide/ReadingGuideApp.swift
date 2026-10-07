import SwiftUI

@main
struct ReadingGuideApp: App {
    @StateObject private var appModel = AppModel()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(appModel)
                .frame(minWidth: 560, minHeight: 620)
        }
        .windowStyle(.hiddenTitleBar)

        MenuBarExtra("Reading Guide", systemImage: appModel.isRunning ? "eye.fill" : "eye") {
            Button(appModel.isRunning ? "Stop Tracking" : "Start Tracking") {
                appModel.toggleTracking()
            }
            Button("Show Reading Guide") {
                NSApplication.shared.activate(ignoringOtherApps: true)
            }
            Divider()
            Button("Quit") {
                NSApplication.shared.terminate(nil)
            }
        }
    }
}
