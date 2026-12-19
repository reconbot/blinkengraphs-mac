import SwiftUI

@main
struct BlinkengraphsApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    // A menu-bar app (LSUIElement): no window until Settings exists.
    var body: some Scene { Settings { EmptyView() } }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let monitor = Monitor()
    private var updates: Updates?
    private var statusBar: StatusBar?
    private var control: ControlServer?

    func applicationDidFinishLaunching(_ notification: Notification) {
        if let shots = ScreenshotRun.requested { ScreenshotRun.run(scenarios: shots.scenarios, out: shots.out) }
        let updates = Updates()
        self.updates = updates
        statusBar = StatusBar(monitor: monitor, updates: updates)
        monitor.start()
        control = ControlServer(monitor: monitor, updates: updates)
        control?.start()
    }

    // History reaches disk before the app exits.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        control?.stop()
        Task {
            await monitor.stop()
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }
}
