import Foundation
import AppKit
import CelestialCoordinates
import StellariumURI
import StellariumClient

public enum ConnectionState: Equatable, Sendable {
    case unknown
    case checking
    case connected(fov: Double?)
    case launching
    case disconnected(String)

    public var label: String {
        switch self {
        case .unknown: return "Not Checked"
        case .checking: return "Checking…"
        case let .connected(fov):
            if let fov {
                return String(format: "Connected (FOV %.2f°)", fov)
            }
            return "Connected"
        case .launching: return "Launching Stellarium…"
        case let .disconnected(msg): return "Disconnected: \(msg)"
        }
    }

    public var isConnected: Bool {
        if case .connected = self { return true }
        return false
    }
}

public struct HUDBanner: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        case success
        case warning
        case error
    }
    public let kind: Kind
    public let title: String
    public let subtitle: String
}

public struct PendingURIConfirmation: Identifiable, Equatable, Sendable {
    public let id = UUID()
    public let rawURI: String
    public let command: StellariumCommand
    public let summary: String
    public let detail: String
}

@MainActor
public final class BridgeAppModel: ObservableObject {
    public let preferences: PreferencesStore
    public let history: HistoryStore
    public let credentials: CredentialStore
    public let clipboard: ClipboardAccessing
    public let launcher: StellariumLaunching
    public let hotKeyService: CarbonHotKeyService
    public let launchAtLogin: LaunchAtLoginService

    private let transport: HTTPTransport
    private let urlOpener: @MainActor (URL) -> Bool
    private let coordinateParser = CoordinateParser()
    private let uriParser = StellariumURIParser()
    private let uriSerializer = StellariumURISerializer()
    private let frameTransformer = FrameTransformer()

    // Quick Go state
    @Published public var inputText: String = "" {
        didSet { reparseInput() }
    }
    @Published public var fovOverrideText: String = ""
    @Published public var resolvedCandidate: ParseCandidate?
    @Published public var ambiguousCandidates: [ParseCandidate] = []
    @Published public var ambiguityReason: AmbiguityReason?
    @Published public var parseErrorMessage: String?
    @Published public var statusMessage: String?
    @Published public var isNavigating: Bool = false
    @Published public var connectionState: ConnectionState = .unknown

    // Presentation callbacks wired by AppDelegate / PanelController
    public var onShowQuickGo: (() -> Void)?
    public var onShowHUD: ((HUDBanner) -> Void)?
    public var onShowPreferences: (() -> Void)?
    public var onShowAbout: (() -> Void)?
    public var onShowWelcomeUsage: (() -> Void)?
    public var onShowURIConfirmation: ((PendingURIConfirmation) -> Void)?

    @Published public var lastHUDBanner: HUDBanner?
    @Published public var pendingURIConfirmation: PendingURIConfirmation?
    @Published public var hotKeyError: String?

    private var activeTask: Task<Void, Never>?
    private var recentURITimestamps: [Date] = []
    private var lastURLAcceptedAt: Date?
    private var lastURLString: String?

    public init(
        preferences: PreferencesStore = PreferencesStore(),
        history: HistoryStore = HistoryStore(),
        credentials: CredentialStore = KeychainCredentialStore(),
        clipboard: ClipboardAccessing = SystemClipboardService(),
        launcher: StellariumLaunching = WorkspaceStellariumLauncher(),
        transport: HTTPTransport = URLSessionHTTPTransport(),
        hotKeyService: CarbonHotKeyService = CarbonHotKeyService(),
        launchAtLogin: LaunchAtLoginService = LaunchAtLoginService(),
        urlOpener: @escaping @MainActor (URL) -> Bool = { NSWorkspace.shared.open($0) }
    ) {
        self.preferences = preferences
        self.history = history
        self.credentials = credentials
        self.clipboard = clipboard
        self.launcher = launcher
        self.transport = transport
        self.hotKeyService = hotKeyService
        self.launchAtLogin = launchAtLogin
        self.urlOpener = urlOpener
    }

    // MARK: - Lifecycle & Hotkey

    public func configureHotKey() {
        hotKeyService.register(shortcut: preferences.hotKeyShortcut) { [weak self] in
            self?.pasteAndGo(fromGlobalShortcut: true)
        }
        hotKeyError = hotKeyService.lastRegistrationError
    }

    public func applyDockIconVisibility() {
        let policy: NSApplication.ActivationPolicy = preferences.showDockIcon ? .regular : .accessory
        NSApp.setActivationPolicy(policy)
    }

    // MARK: - Parsing

    public func reparseInput() {
        let trimmed = inputText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            resolvedCandidate = nil
            ambiguousCandidates = []
            ambiguityReason = nil
            parseErrorMessage = nil
            return
        }

        let options = ParseOptions(
            defaultFrame: preferences.defaultFrame,
            unlabeledDecimalRAPolicy: preferences.unlabeledRAPolicy
        )

        do {
            let outcome = try coordinateParser.parse(trimmed, options: options)
            switch outcome {
            case let .resolved(cand):
                resolvedCandidate = cand
                ambiguousCandidates = []
                ambiguityReason = nil
                parseErrorMessage = nil
            case let .ambiguous(reason, cands, _):
                resolvedCandidate = nil
                ambiguousCandidates = cands
                ambiguityReason = reason
                parseErrorMessage = nil
            }
        } catch let err as CoordinateError {
            resolvedCandidate = nil
            ambiguousCandidates = []
            ambiguityReason = nil
            parseErrorMessage = err.localizedDescription
        } catch {
            resolvedCandidate = nil
            ambiguousCandidates = []
            ambiguityReason = nil
            parseErrorMessage = error.localizedDescription
        }
    }

    public func effectiveFOVDegrees() -> Double? {
        parsedFOVOverride() ?? (preferences.applyDefaultFOV ? preferences.defaultFOVDegrees : nil)
    }

    public func canonicalURI(for candidate: ParseCandidate) -> String? {
        let frame = candidate.coordinate.frame
        guard frame == .icrs || frame == .fk5J2000 else {
            return nil
        }
        return uriSerializer.serializeGoto(
            coordinate: candidate.coordinate,
            fovDegrees: effectiveFOVDegrees()
        )
    }

    public var canonicalURIForResolved: String? {
        resolvedCandidate.flatMap { canonicalURI(for: $0) }
    }

    // MARK: - User Actions

    public func go() {
        if let cand = resolvedCandidate {
            navigateToCandidate(cand, fovOverride: parsedFOVOverride(), showHUDOnSuccess: false)
        } else if !ambiguousCandidates.isEmpty {
            statusMessage = "Select one of the candidate interpretations before navigating."
        } else {
            reparseInput()
            if let cand = resolvedCandidate {
                navigateToCandidate(cand, fovOverride: parsedFOVOverride(), showHUDOnSuccess: false)
            }
        }
    }

    public func selectCandidateAndGo(_ candidate: ParseCandidate) {
        resolvedCandidate = candidate
        ambiguousCandidates = []
        ambiguityReason = nil
        parseErrorMessage = nil
        navigateToCandidate(candidate, fovOverride: parsedFOVOverride(), showHUDOnSuccess: false)
    }

    public func pasteAndGo(fromGlobalShortcut: Bool) {
        guard let raw = clipboard.readString(), !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            let banner = HUDBanner(kind: .warning, title: "Clipboard Empty", subtitle: "Copy astronomical coordinates and try again.")
            emitHUD(banner)
            if !fromGlobalShortcut {
                onShowQuickGo?()
            }
            return
        }

        BridgeLogger.parser.debug("Clipboard read invoked explicitly (bytes: \(raw.utf8.count, privacy: .public))")
        inputText = raw

        if fromGlobalShortcut && preferences.autoExecuteOnShortcut, let cand = resolvedCandidate {
            navigateToCandidate(cand, fovOverride: parsedFOVOverride(), showHUDOnSuccess: true)
        } else {
            onShowQuickGo?()
        }
    }

    public func cancelCurrentNavigation() {
        activeTask?.cancel()
        activeTask = nil
        isNavigating = false
        statusMessage = "Navigation cancelled."
    }

    public func copyNormalizedCoordinates() {
        guard let cand = resolvedCandidate else { return }
        let text = "\(cand.coordinate.formattedSexagesimalPair()) (\(cand.coordinate.formattedDecimalDegrees(fractionDigits: 6))) [\(cand.coordinate.frame.displayName)]"
        clipboard.writeString(text)
        statusMessage = "Copied normalized coordinates."
    }

    public func copyCanonicalURI() {
        guard let uri = canonicalURIForResolved else { return }
        copyURI(uri)
    }

    public func copyURI(_ uriString: String) {
        clipboard.writeString(uriString)
        statusMessage = "Copied canonical stellarium:// URI."
    }

    public func openCanonicalURI(_ uriString: String) {
        guard let url = URL(string: uriString) else {
            statusMessage = "Invalid stellarium:// URI."
            return
        }
        if !urlOpener(url) {
            handleIncomingURL(url)
        }
    }

    public func loadHistoryEntry(_ entry: HistoryEntry) {
        if let coord = entry.coordinate {
            inputText = coord.formattedSexagesimalPair(raFractionDigits: 3, decFractionDigits: 3)
            onShowQuickGo?()
            navigate(to: coord, fovDegrees: nil, summary: entry.summary, canonicalURI: entry.canonicalURI, showHUD: false)
        } else {
            onShowQuickGo?()
        }
    }

    // MARK: - Connection & Launch

    public func probeConnection() async {
        connectionState = .checking
        do {
            let client = try makeClient()
            let status = try await client.getStatus()
            connectionState = .connected(fov: status.view?.fov)
        } catch {
            connectionState = .disconnected(error.localizedDescription)
        }
    }

    public func launchStellarium() {
        activeTask?.cancel()
        activeTask = Task { [weak self] in
            guard let self else { return }
            do {
                _ = try await ensureStellariumReady(forceActivate: true)
                statusMessage = "Stellarium is running and Remote Control is ready."
            } catch is CancellationError {
                statusMessage = "Launch cancelled."
            } catch {
                statusMessage = error.localizedDescription
                connectionState = .disconnected(error.localizedDescription)
            }
        }
    }

    // MARK: - External URI Handling

    public func handleIncomingURL(_ url: URL, now: Date = Date()) {
        let raw = url.absoluteString
        BridgeLogger.uri.info("Received external URI (bytes: \(raw.utf8.count, privacy: .public)): \(raw, privacy: .private)")

        // Rate-limiting & burst coalescing (max 10 URIs / 2 seconds; coalesce identical URI within 250ms)
        recentURITimestamps = recentURITimestamps.filter { now.timeIntervalSince($0) < 2.0 }
        if recentURITimestamps.count >= 10 {
            BridgeLogger.security.warning("Rate-limited incoming URI burst.")
            emitHUD(HUDBanner(kind: .warning, title: "Rate Limit Exceeded", subtitle: "Ignored rapid burst of stellarium:// links."))
            return
        }
        if let lastTime = lastURLAcceptedAt, let lastStr = lastURLString,
           lastStr == raw, now.timeIntervalSince(lastTime) < 0.25 {
            return
        }
        recentURITimestamps.append(now)
        lastURLAcceptedAt = now
        lastURLString = raw

        let command: StellariumCommand
        do {
            command = try uriParser.parse(raw)
        } catch {
            let banner = HUDBanner(kind: .error, title: "Invalid Link Rejected", subtitle: error.localizedDescription)
            emitHUD(banner)
            statusMessage = error.localizedDescription
            return
        }

        let policy = preferences.policy(for: command.commandName)
        switch policy {
        case .deny:
            let banner = HUDBanner(kind: .warning, title: "Link Denied by Policy", subtitle: "Command '\(command.commandName)' is disabled in Preferences.")
            emitHUD(banner)
            return
        case .confirm:
            let pending = PendingURIConfirmation(
                rawURI: raw,
                command: command,
                summary: describeCommand(command).title,
                detail: describeCommand(command).detail
            )
            pendingURIConfirmation = pending
            onShowURIConfirmation?(pending)
        case .allow:
            executeURICommand(command)
        }
    }

    public func confirmPendingURI() {
        guard let pending = pendingURIConfirmation else { return }
        pendingURIConfirmation = nil
        executeURICommand(pending.command)
    }

    public func cancelPendingURI() {
        pendingURIConfirmation = nil
    }

    public func executeURICommand(_ command: StellariumCommand) {
        switch command {
        case let .goto(cmd):
            inputText = cmd.label ?? cmd.coordinate.formattedSexagesimalPair()
            let uri = uriSerializer.serialize(.goto(cmd))
            navigate(
                to: cmd.coordinate,
                fovDegrees: cmd.fovDegrees,
                summary: cmd.label ?? cmd.coordinate.formattedSexagesimalPair(),
                canonicalURI: uri,
                showHUD: true,
                bringToFront: true
            )

        case let .object(cmd):
            activeTask?.cancel()
            isNavigating = true
            statusMessage = "Focusing object \(cmd.name)…"
            activeTask = Task { [weak self] in
                guard let self else { return }
                defer { self.isNavigating = false }
                do {
                    let client = try await ensureStellariumReady(forceActivate: true)
                    launcher.activateStellariumIfRunning(appPath: preferences.stellariumAppPath)
                    let objMode = ObjectSelectionMode(rawValue: cmd.mode.rawValue) ?? .center
                    try await client.focusObject(name: cmd.name, mode: objMode)
                    if let fov = cmd.fovDegrees {
                        try await client.setFOV(degrees: fov)
                    }
                    launcher.activateStellariumIfRunning(appPath: preferences.stellariumAppPath)
                    let uri = uriSerializer.serialize(.object(cmd))
                    recordHistory(commandName: "object", summary: cmd.name, coordinate: nil, canonicalURI: uri)
                    statusMessage = "Focused '\(cmd.name)'."
                    emitHUD(HUDBanner(kind: .success, title: "Focused \(cmd.name)", subtitle: "Mode: \(cmd.mode.rawValue)"))
                } catch is CancellationError {
                    statusMessage = "Cancelled."
                } catch {
                    statusMessage = error.localizedDescription
                    emitHUD(HUDBanner(kind: .error, title: "Object Navigation Failed", subtitle: error.localizedDescription))
                }
            }

        case .launch:
            launchStellarium()

        case let .time(cmd):
            activeTask?.cancel()
            activeTask = Task { [weak self] in
                guard let self else { return }
                do {
                    let client = try await ensureStellariumReady(forceActivate: preferences.bringStellariumToFront)
                    try await client.setTime(utcDate: cmd.utcDate)
                    statusMessage = "Set simulation time to \(cmd.canonicalUTCTimestamp)."
                    emitHUD(HUDBanner(kind: .success, title: "Time Updated", subtitle: cmd.canonicalUTCTimestamp))
                } catch {
                    statusMessage = error.localizedDescription
                    emitHUD(HUDBanner(kind: .error, title: "Time Update Failed", subtitle: error.localizedDescription))
                }
            }

        case let .location(cmd):
            activeTask?.cancel()
            activeTask = Task { [weak self] in
                guard let self else { return }
                do {
                    let client = try await ensureStellariumReady(forceActivate: preferences.bringStellariumToFront)
                    try await client.setLocation(
                        latitudeDegrees: cmd.latitudeDegrees,
                        longitudeDegrees: cmd.longitudeDegrees,
                        altitudeMeters: cmd.altitudeMeters,
                        name: cmd.name,
                        planet: cmd.planet
                    )
                    statusMessage = String(format: "Set location to %.4f°, %.4f°.", cmd.latitudeDegrees, cmd.longitudeDegrees)
                    emitHUD(HUDBanner(kind: .success, title: "Location Updated", subtitle: cmd.name ?? "\(cmd.latitudeDegrees), \(cmd.longitudeDegrees)"))
                } catch {
                    statusMessage = error.localizedDescription
                    emitHUD(HUDBanner(kind: .error, title: "Location Update Failed", subtitle: error.localizedDescription))
                }
            }

        case .paste:
            pasteAndGo(fromGlobalShortcut: true)
        }
    }

    // MARK: - Internal Navigation Pipeline

    private func navigateToCandidate(_ candidate: ParseCandidate, fovOverride: Double?, showHUDOnSuccess: Bool) {
        let fov = fovOverride ?? (preferences.applyDefaultFOV ? preferences.defaultFOVDegrees : nil)
        let uri = uriSerializer.serializeGoto(coordinate: candidate.coordinate, fovDegrees: fov)
        navigate(
            to: candidate.coordinate,
            fovDegrees: fov,
            summary: candidate.coordinate.formattedSexagesimalPair(),
            canonicalURI: uri,
            showHUD: showHUDOnSuccess
        )
    }

    private func navigate(
        to coordinate: EquatorialCoordinate,
        fovDegrees: Double?,
        summary: String,
        canonicalURI: String,
        showHUD: Bool,
        bringToFront: Bool? = nil
    ) {
        activeTask?.cancel()
        isNavigating = true
        statusMessage = "Navigating to \(coordinate.formattedSexagesimalPair())…"
        let shouldBringToFront = bringToFront ?? preferences.bringStellariumToFront

        activeTask = Task { [weak self] in
            guard let self else { return }
            defer { self.isNavigating = false }
            do {
                let client = try await ensureStellariumReady(forceActivate: shouldBringToFront)
                if shouldBringToFront {
                    launcher.activateStellariumIfRunning(appPath: preferences.stellariumAppPath)
                }
                let navigator = StellariumNavigator(client: client)
                let result = try await navigator.navigate(
                    to: coordinate,
                    mode: preferences.movementMode,
                    fovDegrees: fovDegrees,
                    verifyPointing: preferences.verifyPointing,
                    settleDelayNanoseconds: preferences.verifyPointing ? 800_000_000 : 0
                )

                if shouldBringToFront {
                    launcher.activateStellariumIfRunning(appPath: preferences.stellariumAppPath)
                }

                recordHistory(
                    commandName: "goto",
                    summary: summary,
                    coordinate: result.requestedJ2000,
                    canonicalURI: canonicalURI
                )

                if let partial = result.partialError {
                    let msg = "Centered sky position, but a secondary step failed: \(partial.localizedDescription)"
                    statusMessage = msg
                    emitHUD(HUDBanner(kind: .warning, title: "Partially Completed", subtitle: msg))
                } else {
                    var detail = "J2000 \(result.requestedJ2000.formattedSexagesimalPair())"
                    if let errArcsec = result.angularErrorArcseconds {
                        detail += String(format: " (err %.2f″)", errArcsec)
                    }
                    statusMessage = "Centered: \(detail)"
                    if showHUD {
                        emitHUD(HUDBanner(kind: .success, title: "Centered Stellarium", subtitle: detail))
                    }
                }
            } catch is CancellationError {
                statusMessage = "Navigation cancelled."
            } catch {
                statusMessage = error.localizedDescription
                connectionState = .disconnected(error.localizedDescription)
                if showHUD {
                    emitHUD(HUDBanner(kind: .error, title: "Navigation Failed", subtitle: error.localizedDescription))
                }
            }
        }
    }

    private func ensureStellariumReady(forceActivate: Bool) async throws -> StellariumClient {
        let client = try makeClient()
        do {
            let status = try await client.getStatus()
            connectionState = .connected(fov: status.view?.fov)
            if forceActivate {
                launcher.activateStellariumIfRunning(appPath: preferences.stellariumAppPath)
            }
            return client
        } catch let err as StellariumClientError {
            if case .authenticationRequired = err { throw err }
            if case .authenticationFailed = err { throw err }
            guard preferences.autoLaunch else { throw err }
        }

        if !launcher.isStellariumRunning(appPath: preferences.stellariumAppPath) {
            connectionState = .launching
            statusMessage = "Launching Stellarium…"
            try await launcher.launchStellarium(at: preferences.stellariumAppPath, activate: forceActivate)
        }

        let navigator = StellariumNavigator(client: client)
        let status = try await navigator.waitUntilReady(timeoutSeconds: 20.0, pollIntervalNanoseconds: 350_000_000)
        connectionState = .connected(fov: status.view?.fov)
        return client
    }

    private func makeClient() throws -> StellariumClient {
        let config = try StellariumEndpointConfig(host: preferences.host, port: preferences.port, timeoutSeconds: 5.0)
        let creds = credentials
        return StellariumClient(config: config, transport: transport) {
            try? creds.loadPassword()
        }
    }

    private func parsedFOVOverride() -> Double? {
        let s = fovOverrideText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty, let v = Double(s), v > 0 && v <= 235 else { return nil }
        return v
    }

    private func recordHistory(commandName: String, summary: String, coordinate: EquatorialCoordinate?, canonicalURI: String) {
        guard preferences.historyEnabled else { return }
        history.record(HistoryEntry(
            commandName: commandName,
            summary: summary,
            coordinate: coordinate,
            canonicalURI: canonicalURI
        ))
    }

    private func emitHUD(_ banner: HUDBanner) {
        lastHUDBanner = banner
        onShowHUD?(banner)
    }

    private func describeCommand(_ command: StellariumCommand) -> (title: String, detail: String) {
        switch command {
        case let .goto(g):
            return ("Navigate to Coordinates", "J2000 \(g.coordinate.formattedSexagesimalPair())" + (g.label.map { " (\($0))" } ?? ""))
        case let .object(o):
            return ("Select & Center Object", "Object: \(o.name) (mode: \(o.mode.rawValue))")
        case .launch:
            return ("Launch Stellarium", "Start Stellarium Desktop at \(preferences.stellariumAppPath)")
        case let .time(t):
            return ("Change Simulation Time", "Set Stellarium clock to UTC \(t.canonicalUTCTimestamp)")
        case let .location(l):
            return ("Change Observer Location", String(format: "Lat %.4f°, Lon %.4f° (east-positive)", l.latitudeDegrees, l.longitudeDegrees))
        case .paste:
            return ("Read Clipboard & Navigate", "Allow external link to trigger a one-time clipboard coordinate read?")
        }
    }
}
