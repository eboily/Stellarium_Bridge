import SwiftUI
import AppKit
import Carbon
import CelestialCoordinates
import StellariumClient

public struct PreferencesView: View {
    @ObservedObject var model: BridgeAppModel
    @ObservedObject var preferences: PreferencesStore
    @ObservedObject var launchAtLogin: LaunchAtLoginService

    @State private var passwordInput: String = ""
    @State private var passwordStatus: String?
    @State private var isRecordingShortcut: Bool = false
    @State private var eventMonitor: Any?

    public init(model: BridgeAppModel) {
        self.model = model
        self.preferences = model.preferences
        self.launchAtLogin = model.launchAtLogin
    }

    public var body: some View {
        TabView {
            connectionTab
                .tabItem { Label("Connection", systemImage: "network") }
            parsingNavigationTab
                .tabItem { Label("Coordinates", systemImage: "scope") }
            shortcutsHistoryTab
                .tabItem { Label("Shortcuts & History", systemImage: "keyboard") }
            securityURITab
                .tabItem { Label("Links & Security", systemImage: "link") }
        }
        .padding(16)
        .frame(width: 560, height: 470)
        .onAppear {
            passwordInput = (try? model.credentials.loadPassword()) ?? ""
        }
        .onDisappear {
            stopRecordingShortcut()
        }
    }

    private var connectionTab: some View {
        Form {
            Section("Stellarium Remote Control Endpoint") {
                TextField("Host", text: $preferences.host)
                    .textFieldStyle(.roundedBorder)
                TextField("Port", value: $preferences.port, format: .number)
                    .textFieldStyle(.roundedBorder)

                if let cfg = try? StellariumEndpointConfig(host: preferences.host, port: preferences.port), !cfg.isLoopback {
                    Label("Non-loopback host: Remote Control uses plain HTTP without TLS. Ensure you trust this local network.", systemImage: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }

                HStack {
                    SecureField("Remote Control Password (Keychain)", text: $passwordInput)
                        .textFieldStyle(.roundedBorder)
                    Button("Save") {
                        do {
                            try model.credentials.savePassword(passwordInput)
                            passwordStatus = passwordInput.isEmpty ? "Removed password from Keychain." : "Saved password to Keychain."
                        } catch {
                            passwordStatus = "Keychain error: \(error.localizedDescription)"
                        }
                    }
                    Button("Clear") {
                        passwordInput = ""
                        try? model.credentials.deletePassword()
                        passwordStatus = "Removed password from Keychain."
                    }
                }
                if let passwordStatus {
                    Text(passwordStatus).font(.caption).foregroundStyle(.secondary)
                }

                HStack {
                    Button("Test Connection") {
                        Task { await model.probeConnection() }
                    }
                    Spacer()
                    Text(model.connectionState.label)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Section("Stellarium Installation") {
                HStack {
                    TextField("Application Path", text: $preferences.stellariumAppPath)
                        .textFieldStyle(.roundedBorder)
                    Button("Browse…") {
                        let panel = NSOpenPanel()
                        panel.allowedContentTypes = [.applicationBundle]
                        panel.allowsMultipleSelection = false
                        panel.directoryURL = URL(fileURLWithPath: "/Applications")
                        if panel.runModal() == .OK, let url = panel.url {
                            preferences.stellariumAppPath = url.path
                        }
                    }
                }
                Toggle("Launch Stellarium automatically if not running", isOn: $preferences.autoLaunch)
                Toggle("Bring Stellarium to front after navigation", isOn: $preferences.bringStellariumToFront)
            }
        }
        .formStyle(.grouped)
    }

    private var parsingNavigationTab: some View {
        Form {
            Section("Coordinate Defaults") {
                Picker("Assumed Frame (when omitted)", selection: $preferences.defaultFrame) {
                    Text("FK5 / J2000.0 (Recommended)").tag(ReferenceFrame.fk5J2000)
                    Text("ICRS").tag(ReferenceFrame.icrs)
                }
                Picker("Unlabeled Decimal RA (< 24)", selection: $preferences.unlabeledRAPolicy) {
                    Text("Ask every time (Recommended)").tag(UnlabeledDecimalRAPolicy.ambiguous)
                    Text("Prefer Degrees").tag(UnlabeledDecimalRAPolicy.preferDegrees)
                    Text("Prefer Hours").tag(UnlabeledDecimalRAPolicy.preferHours)
                }
            }

            Section("Motion & Field of View") {
                Picker("Navigation Mode", selection: $preferences.movementMode) {
                    ForEach(MovementMode.allCases, id: \.self) { m in
                        Text(m.displayName).tag(m)
                    }
                }
                Toggle("Verify pointing after navigation", isOn: $preferences.verifyPointing)
                Toggle("Apply default FOV when unspecified", isOn: $preferences.applyDefaultFOV)
                if preferences.applyDefaultFOV {
                    TextField("Default FOV (°)", value: $preferences.defaultFOVDegrees, format: .number)
                        .textFieldStyle(.roundedBorder)
                }
            }
        }
        .formStyle(.grouped)
    }

    private var shortcutsHistoryTab: some View {
        Form {
            Section("Global Shortcut & Clipboard") {
                HStack {
                    Text("Global Paste & Go Shortcut:")
                    Spacer()
                    Text(isRecordingShortcut ? "Press new key combo…" : preferences.hotKeyShortcut.displayString)
                        .font(.body.monospaced())
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(RoundedRectangle(cornerRadius: 6).fill(Color.secondary.opacity(0.15)))
                    Button(isRecordingShortcut ? "Cancel" : "Record") {
                        if isRecordingShortcut {
                            stopRecordingShortcut()
                        } else {
                            startRecordingShortcut()
                        }
                    }
                    Button("Reset") {
                        stopRecordingShortcut()
                        preferences.hotKeyShortcut = .defaultShortcut
                        model.configureHotKey()
                    }
                    Button(preferences.hotKeyShortcut.enabled ? "Disable" : "Enable") {
                        var s = preferences.hotKeyShortcut
                        s.enabled.toggle()
                        preferences.hotKeyShortcut = s
                        model.configureHotKey()
                    }
                }
                if let err = model.hotKeyError {
                    Text(err).font(.caption).foregroundStyle(.orange)
                }
                Toggle("Navigate immediately when shortcut clipboard is unambiguous", isOn: $preferences.autoExecuteOnShortcut)
            }

            Section("Application Behavior & History") {
                Toggle("Launch Stellarium Bridge at login", isOn: Binding(
                    get: { launchAtLogin.isEnabled },
                    set: { launchAtLogin.setEnabled($0) }
                ))
                if let err = launchAtLogin.statusError {
                    Text(err).font(.caption).foregroundStyle(.secondary)
                }
                Toggle("Show Dock icon", isOn: Binding(
                    get: { preferences.showDockIcon },
                    set: { newVal in
                        preferences.showDockIcon = newVal
                        model.applyDockIconVisibility()
                    }
                ))
                Toggle("Keep recent destinations history", isOn: $preferences.historyEnabled)
                HStack {
                    Text("Stored history entries: \(model.history.entries.count)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Clear History", role: .destructive) {
                        model.history.clear()
                    }
                    .disabled(model.history.entries.isEmpty)
                }
            }
        }
        .formStyle(.grouped)
    }

    private var securityURITab: some View {
        Form {
            Section("External URI Command Policies") {
                ForEach(["goto", "object", "launch", "time", "location", "paste"], id: \.self) { cmd in
                    Picker(cmd, selection: Binding(
                        get: { preferences.policy(for: cmd) },
                        set: { preferences.setPolicy($0, for: cmd) }
                    )) {
                        ForEach(URICommandPolicy.allCases, id: \.self) { p in
                            Text(p.displayName).tag(p)
                        }
                    }
                }
            }

            Section("macOS Scheme Registration Diagnostics") {
                let info = model.launcher.schemeHandlerDiagnostics(for: "stellarium")
                LabeledContent("stellarium:// Handler") {
                    Text(info.handlerURL?.lastPathComponent ?? "None registered")
                        .font(.caption)
                }
                if let bid = info.handlerBundleID {
                    LabeledContent("Handler Bundle ID") {
                        Text(bid).font(.caption.monospaced())
                    }
                }
                if !info.isSelf {
                    Text("Package and install Stellarium Bridge.app to /Applications so Launch Services registers stellarium://.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
    }

    private func startRecordingShortcut() {
        isRecordingShortcut = true
        eventMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            var carbonMods: UInt32 = 0
            if flags.contains(.command) { carbonMods |= UInt32(cmdKey) }
            if flags.contains(.shift) { carbonMods |= UInt32(shiftKey) }
            if flags.contains(.option) { carbonMods |= UInt32(optionKey) }
            if flags.contains(.control) { carbonMods |= UInt32(controlKey) }

            if event.keyCode == UInt16(kVK_Escape) {
                stopRecordingShortcut()
                return nil
            }
            guard carbonMods != 0 else { return nil }
            preferences.hotKeyShortcut = HotKeyShortcut(
                enabled: true,
                keyCode: UInt32(event.keyCode),
                carbonModifiers: carbonMods
            )
            model.configureHotKey()
            stopRecordingShortcut()
            return nil
        }
    }

    private func stopRecordingShortcut() {
        isRecordingShortcut = false
        if let monitor = eventMonitor {
            NSEvent.removeMonitor(monitor)
            eventMonitor = nil
        }
    }
}
