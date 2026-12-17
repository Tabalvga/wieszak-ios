import SwiftUI
import BackgroundTasks

let wieszakBgTaskId = "pl.wieszak.app.refresh"

@main
struct WieszakApp: App {
    @StateObject private var model = AppModel.shared

    init() {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: wieszakBgTaskId, using: nil) { task in
            guard let refreshTask = task as? BGAppRefreshTask else {
                task.setTaskCompleted(success: false)
                return
            }
            Task { @MainActor in
                AppModel.shared.handleBackgroundRefresh(task: refreshTask)
            }
        }
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(model)
        }
    }
}
