import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var monitor: PowerMonitor?
    private var menuBarController: MenuBarController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Ensure single instance so status bar never gets duplicate icons
        if let bundleID = Bundle.main.bundleIdentifier {
            let running = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
            let currentPID = ProcessInfo.processInfo.processIdentifier
            if running.contains(where: { $0.processIdentifier != currentPID }) {
                NSApp.terminate(nil)
                return
            }
        }

        let monitor = PowerMonitor()
        let controller = MenuBarController(monitor: monitor)
        self.monitor = monitor
        self.menuBarController = controller
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        menuBarController?.showPopover()
        return true
    }
}
