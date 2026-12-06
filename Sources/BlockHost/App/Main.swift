import SwiftUI
import AppKit

@main
enum Entry {
    static func main() {
        let args = CommandLine.arguments
        if args.count > 1, args[1].hasPrefix("--") {
            CLI.run(Array(args.dropFirst()))
            return
        }
        // Запись в stdin упавшего сервера не должна ронять приложение.
        signal(SIGPIPE, SIG_IGN)
        BlockHostApp.main()
    }
}

struct BlockHostApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @State private var store = AppStore.shared
    @State private var loc = Localizer.shared

    var body: some Scene {
        Window("BlockHost", id: "main") {
            RootView()
                .environment(store)
                .environment(loc)
                .frame(minWidth: 1040, minHeight: 680)
                .preferredColorScheme(.dark)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1240, height: 800)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button(tr("Новый сервер", "New Server")) { store.route = .create }
                    .keyboardShortcut("n")
            }
            CommandGroup(replacing: .appSettings) {
                Button(tr("Настройки…", "Settings…")) { store.route = .settings }
                    .keyboardShortcut(",")
            }
        }

        MenuBarExtra(isInserted: Binding(get: { store.showMenuBarIcon }, set: { store.showMenuBarIcon = $0 })) {
            MenuBarContent()
                .environment(store)
        } label: {
            Image(systemName: store.runningCount > 0 ? "cube.fill" : "cube")
        }
        .menuBarExtraStyle(.menu)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.appearance = NSAppearance(named: .darkAqua)
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        MainActor.assumeIsolated {
            let store = AppStore.shared
            guard store.runningCount > 0 else { return .terminateNow }
            let alert = NSAlert()
            alert.messageText = tr("Остановить серверы и выйти?", "Stop servers and quit?")
            alert.informativeText = tr("Запущено серверов: \(store.runningCount). Они будут корректно остановлены с сохранением мира.",
                                       "Running servers: \(store.runningCount). They will be stopped gracefully and worlds saved.")
            alert.addButton(withTitle: tr("Остановить и выйти", "Stop and Quit"))
            alert.addButton(withTitle: tr("Отмена", "Cancel"))
            guard alert.runModal() == .alertFirstButtonReturn else { return .terminateCancel }
            store.stopAll {
                NSApp.reply(toApplicationShouldTerminate: true)
            }
            return .terminateLater
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        true
    }
}
