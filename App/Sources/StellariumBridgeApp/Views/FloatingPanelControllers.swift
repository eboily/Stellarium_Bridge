import AppKit
import SwiftUI

@MainActor
public final class FloatingPanelControllers {
    private var quickGoPanel: NSPanel?
    private var preferencesWindow: NSWindow?
    private var aboutWindow: NSWindow?
    private var welcomeWindow: NSWindow?
    private var hudWindow: NSPanel?
    private var confirmationWindow: NSPanel?
    private var hudDismissTask: Task<Void, Never>?

    public init() {}

    public func showQuickGo(model: BridgeAppModel) {
        if let existing = quickGoPanel {
            existing.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 540, height: 400),
            styleMask: [.titled, .closable, .nonactivatingPanel, .utilityWindow],
            backing: .buffered,
            defer: false
        )
        panel.title = "Stellarium Bridge — Quick Go"
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.isReleasedWhenClosed = false
        panel.center()
        panel.contentView = NSHostingView(rootView: QuickGoView(model: model) { [weak panel] in
            panel?.close()
        })
        self.quickGoPanel = panel
        panel.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    public func showPreferences(model: BridgeAppModel) {
        if let existing = preferencesWindow {
            existing.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        let win = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 560, height: 470),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        win.title = "Stellarium Bridge Preferences"
        win.isReleasedWhenClosed = false
        win.center()
        win.contentView = NSHostingView(rootView: PreferencesView(model: model))
        self.preferencesWindow = win
        win.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    public func showAbout() {
        if let existing = aboutWindow {
            existing.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        let win = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 340, height: 220),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        win.title = "About Stellarium Bridge"
        win.isReleasedWhenClosed = false
        win.center()
        win.contentView = NSHostingView(rootView: AboutView())
        self.aboutWindow = win
        win.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    public func showWelcomeUsage(model: BridgeAppModel) {
        if let existing = welcomeWindow {
            existing.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        let win = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 580, height: 470),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        win.title = "Stellarium Bridge — URI Protocol & Examples"
        win.isReleasedWhenClosed = false
        win.center()
        win.contentView = NSHostingView(rootView: WelcomeUsageView(model: model) { [weak win] in
            win?.close()
        })
        self.welcomeWindow = win
        win.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    public func showHUD(_ banner: HUDBanner) {
        hudDismissTask?.cancel()

        let view = HStack(spacing: 10) {
            Image(systemName: iconName(for: banner.kind))
                .foregroundStyle(color(for: banner.kind))
                .font(.title3)
            VStack(alignment: .leading, spacing: 2) {
                Text(banner.title).font(.caption.bold())
                Text(banner.subtitle).font(.caption2).foregroundStyle(.secondary).lineLimit(2)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(.ultraThickMaterial, in: RoundedRectangle(cornerRadius: 12))
        .frame(width: 340)

        let panel = hudWindow ?? NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 340, height: 64),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.level = .statusBar
        panel.ignoresMouseEvents = true
        panel.collectionBehavior = [.canJoinAllSpaces, .transient]
        panel.contentView = NSHostingView(rootView: view)

        if let screen = NSScreen.main {
            let x = screen.visibleFrame.maxX - 360
            let y = screen.visibleFrame.maxY - 84
            panel.setFrameOrigin(NSPoint(x: x, y: y))
        }
        self.hudWindow = panel
        panel.orderFrontRegardless()

        hudDismissTask = Task { @MainActor [weak panel] in
            try? await Task.sleep(nanoseconds: 2_800_000_000)
            guard !Task.isCancelled else { return }
            panel?.orderOut(nil)
        }
    }

    public func showURIConfirmation(_ pending: PendingURIConfirmation, model: BridgeAppModel) {
        let view = VStack(alignment: .leading, spacing: 12) {
            Label("External Link Confirmation", systemImage: "exclamationmark.shield.fill")
                .font(.headline)
            Text(pending.summary)
                .font(.subheadline.bold())
            Text(pending.detail)
                .font(.callout)
            Text(pending.rawURI)
                .font(.caption.monospaced())
                .foregroundStyle(.secondary)
                .lineLimit(3)
                .textSelection(.enabled)
            HStack {
                Spacer()
                Button("Deny") {
                    model.cancelPendingURI()
                    self.confirmationWindow?.close()
                }
                .keyboardShortcut(.cancelAction)
                Button("Allow Once") {
                    model.confirmPendingURI()
                    self.confirmationWindow?.close()
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(18)
        .frame(width: 440)

        let panel = confirmationWindow ?? NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 440, height: 210),
            styleMask: [.titled, .closable, .utilityWindow],
            backing: .buffered,
            defer: false
        )
        panel.title = "Confirm stellarium:// Action"
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.isReleasedWhenClosed = false
        panel.center()
        panel.contentView = NSHostingView(rootView: view)
        self.confirmationWindow = panel
        panel.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func iconName(for kind: HUDBanner.Kind) -> String {
        switch kind {
        case .success: return "checkmark.circle.fill"
        case .warning: return "exclamationmark.triangle.fill"
        case .error: return "xmark.octagon.fill"
        }
    }

    private func color(for kind: HUDBanner.Kind) -> Color {
        switch kind {
        case .success: return .green
        case .warning: return .orange
        case .error: return .red
        }
    }
}
