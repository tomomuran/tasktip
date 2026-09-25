import AppKit

@main
enum TasktipMain {
    static func main() {
        let application = NSApplication.shared
        let delegate = AppDelegate()
        application.delegate = delegate
        application.setActivationPolicy(.accessory)
        application.run()
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItemController: StatusItemController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        do {
            let appState = try AppState()
            statusItemController = StatusItemController(appState: appState)
            appState.requestNotificationAuthorization()
        } catch {
            let alert = NSAlert()
            alert.alertStyle = .critical
            alert.messageText = "保存データを読み込めませんでした"
            alert.informativeText = "データの上書きを防ぐため、Tasktipを終了します。\n\n\(error.localizedDescription)"
            alert.addButton(withTitle: "終了")
            NSApp.activate(ignoringOtherApps: true)
            alert.runModal()
            NSApp.terminate(nil)
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    // 終了ボタン・⌘Q・ログアウトのどの経路もここを通る
    func applicationWillTerminate(_ notification: Notification) {
        statusItemController?.commitPendingEdits()
    }
}
