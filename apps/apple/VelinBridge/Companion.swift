import AppKit
import VelinLinked

@MainActor
private final class Delegate: NSObject, NSApplicationDelegate {
    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls where url.isFileURL { LinkedBoardWindows.open(url) }
        application.activate(ignoringOtherApps: true)
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

@main
@MainActor
private enum Companion {
    static func main() {
        let app = NSApplication.shared
        let delegate = Delegate()
        app.setActivationPolicy(.regular)
        app.delegate = delegate
        let bar = NSMenu()
        let entry = NSMenuItem()
        let menu = NSMenu()
        menu.addItem(withTitle: "Quit Velin Linked Boards", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        entry.submenu = menu; bar.addItem(entry); app.mainMenu = bar
        withExtendedLifetime(delegate) { app.run() }
    }
}
