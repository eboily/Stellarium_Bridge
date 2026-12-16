import AppKit
import SwiftUI

@MainActor
public final class BridgeAppDelegate: NSObject, NSApplicationDelegate {
    public static var launchFlags = AppLaunchFlags()

    public let model = BridgeAppModel()
    private let panels = FloatingPanelControllers()

    public func applicationDidFinishLaunching(_ notification: Notification) {
        model.applyDockIconVisibility()
        model.onShowQuickGo = { [weak self] in
            guard let self else { return }
            self.panels.showQuickGo(model: self.model)
        }
        model.onShowPreferences = { [weak self] in
            guard let self else { return }
            self.panels.showPreferences(model: self.model)
        }
        model.onShowAbout = { [weak self] in
            self?.panels.showAbout()
        }
        model.onShowWelcomeUsage = { [weak self] in
            guard let self else { return }
            self.panels.showWelcomeUsage(model: self.model)
        }
        model.onShowHUD = { [weak self] banner in
            self?.panels.showHUD(banner)
        }
        model.onShowURIConfirmation = { [weak self] pending in
            guard let self else { return }
            self.panels.showURIConfirmation(pending, model: self.model)
        }

        model.configureHotKey()

        if Self.launchFlags.openQuickGo {
            panels.showQuickGo(model: model)
        } else if !Self.launchFlags.noWelcome && model.preferences.showWelcomeOnStartup {
            panels.showWelcomeUsage(model: model)
        }

        Task {
            await model.probeConnection()
        }
    }

    /// Primary Launch Services URL handler for cold start, warm start, and LSUIElement menu-bar operation.
    public func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls {
            model.handleIncomingURL(url)
        }
    }

    public func applicationWillTerminate(_ notification: Notification) {
        model.hotKeyService.unregister()
    }
}

@main
enum StellariumBridgeEntryPoint {
    @MainActor
    static func main() {
        switch AppStartupCLI.parse(arguments: CommandLine.arguments) {
        case let .printHelp(helpText):
            print(helpText)
            Foundation.exit(0)
        case let .printVersion(versionText):
            print(versionText)
            Foundation.exit(0)
        case let .launch(flags, banner):
            BridgeAppDelegate.launchFlags = flags
            print(banner)
            fflush(stdout)
            StellariumBridgeApplication.main()
        }
    }
}

struct StellariumBridgeApplication: App {
    @NSApplicationDelegateAdaptor(BridgeAppDelegate.self) private var delegate

    var body: some Scene {
        MenuBarExtra("Stellarium Bridge", systemImage: "scope") {
            MenuBarContentView(model: delegate.model)
        }
    }
}

private struct MenuBarContentView: View {
    @ObservedObject var model: BridgeAppModel

    var body: some View {
        Button("Quick Go…") {
            model.onShowQuickGo?()
        }
        .keyboardShortcut("g", modifiers: [.command])

        Button("Paste & Go (\(model.preferences.hotKeyShortcut.displayString))") {
            model.pasteAndGo(fromGlobalShortcut: false)
        }

        Divider()

        Text("Status: \(model.connectionState.label)")
        Button("Check Connection") {
            Task { await model.probeConnection() }
        }
        Button("Launch Stellarium") {
            model.launchStellarium()
        }

        if !model.history.entries.isEmpty {
            Divider()
            Menu("Recent Destinations") {
                ForEach(model.history.entries.prefix(10)) { entry in
                    Button(entry.summary) {
                        model.loadHistoryEntry(entry)
                    }
                }
                Divider()
                Button("Clear History") {
                    model.history.clear()
                }
            }
        }

        Divider()

        Button("Copy URI for Current Position") {
            model.copyCanonicalURI()
        }
        .disabled(model.canonicalURIForResolved == nil)

        Button("URI Protocol & Examples…") {
            model.onShowWelcomeUsage?()
        }

        Button("Preferences…") {
            model.onShowPreferences?()
        }
        .keyboardShortcut(",", modifiers: [.command])

        Button("About Stellarium Bridge") {
            model.onShowAbout?()
        }

        Divider()

        Button("Quit Stellarium Bridge") {
            NSApp.terminate(nil)
        }
        .keyboardShortcut("q", modifiers: [.command])
    }
}
