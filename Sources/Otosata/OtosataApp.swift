import SwiftUI

@main
struct OtosataApp: App {
    @StateObject private var session = MonitorSession()

    var body: some Scene {
        MenuBarExtra {
            MonitorPopover(model: session.monitor)
        } label: {
            MonitorMenuLabel(presentation: session.presentation)
        }
        .menuBarExtraStyle(.window)
        .commands {
            SoundDisplayCommands(model: session.monitor, presentation: session.presentation)
        }
    }
}
