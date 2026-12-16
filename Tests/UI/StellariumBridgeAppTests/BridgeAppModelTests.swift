import Foundation
import XCTest
import CelestialCoordinates
import StellariumURI
import StellariumClient
@testable import StellariumBridgeApp

@MainActor
private final class MockClipboard: ClipboardAccessing {
    var content: String?
    private(set) var readCount = 0

    init(content: String? = nil) {
        self.content = content
    }

    func readString() -> String? {
        readCount += 1
        return content
    }

    func writeString(_ text: String) {
        content = text
    }
}

@MainActor
private final class MockLauncher: StellariumLaunching {
    var running = true
    var launchCalls = 0
    var activateCalls = 0

    func isStellariumRunning(appPath: String) -> Bool { running }
    func launchStellarium(at appPath: String, activate: Bool) async throws {
        launchCalls += 1
        running = true
    }
    func activateStellariumIfRunning(appPath: String) {
        activateCalls += 1
    }
    func discoverInstalledStellariumBundles() -> [URL] { [] }
    func schemeHandlerDiagnostics(for scheme: String) -> SchemeHandlerInfo {
        SchemeHandlerInfo(scheme: scheme, handlerURL: nil, handlerBundleID: nil, isSelf: false)
    }
}

private final class AppMockTransport: HTTPTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var requests: [HTTPRequest] = []
    private let handler: @Sendable (HTTPRequest) -> HTTPResponse

    init(handler: @escaping @Sendable (HTTPRequest) -> HTTPResponse) {
        self.handler = handler
    }

    func send(_ request: HTTPRequest) async throws -> HTTPResponse {
        lock.withLock { requests.append(request) }
        return handler(request)
    }

    var recordedPaths: [String] {
        lock.withLock { requests.map(\.url.path) }
    }
}

@MainActor
final class BridgeAppModelTests: XCTestCase {
    private func makeModel(
        clipboardText: String? = nil,
        transportHandler: @escaping @Sendable (HTTPRequest) -> HTTPResponse = { req in
            if req.url.path == "/api/main/status" {
                return HTTPResponse(statusCode: 200, body: Data("{\"view\":{\"fov\":60}}".utf8))
            }
            if req.url.path == "/api/objects/find" {
                return HTTPResponse(statusCode: 200, body: Data("[\"M31\"]".utf8))
            }
            return HTTPResponse(statusCode: 200, body: Data("ok".utf8))
        }
    ) -> (BridgeAppModel, MockClipboard, MockLauncher, AppMockTransport, UserDefaults) {
        let suiteName = "io.github.eboily.stellarium-bridge.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        let prefs = PreferencesStore(defaults: defaults)
        prefs.verifyPointing = false
        let tempHistory = FileManager.default.temporaryDirectory.appendingPathComponent("history-\(UUID().uuidString).json")
        let history = HistoryStore(fileURL: tempHistory)
        let clipboard = MockClipboard(content: clipboardText)
        let launcher = MockLauncher()
        let transport = AppMockTransport(handler: transportHandler)
        let creds = InMemoryCredentialStore(initialPassword: "test")
        let model = BridgeAppModel(
            preferences: prefs,
            history: history,
            credentials: creds,
            clipboard: clipboard,
            launcher: launcher,
            transport: transport
        )
        return (model, clipboard, launcher, transport, defaults)
    }

    func testQuickGoParsingAmbiguityAndSelection() async throws {
        let (model, clipboard, _, transport, _) = makeModel()

        // No silent clipboard or network access on init
        XCTAssertEqual(clipboard.readCount, 0)
        XCTAssertEqual(transport.recordedPaths.count, 0)

        // Ambiguous input shows candidates
        model.inputText = "12.5, 45.3"
        XCTAssertNil(model.resolvedCandidate)
        XCTAssertEqual(model.ambiguousCandidates.count, 2)
        XCTAssertEqual(model.ambiguityReason, .unlabeledDecimalRA)

        // Selecting hours candidate navigates
        model.selectCandidateAndGo(model.ambiguousCandidates[1])
        try await Task.sleep(nanoseconds: 100_000_000)

        XCTAssertTrue(transport.recordedPaths.contains("/api/main/focus"))
        XCTAssertEqual(model.history.entries.count, 1)
        XCTAssertEqual(model.history.entries[0].coordinate?.raDegrees ?? -1, 187.5, accuracy: 1e-8)
    }

    func testSilentPasteAndGoVsAmbiguousFallback() async throws {
        // Unambiguous clipboard with autoExecuteOnShortcut = true navigates silently with HUD
        let (model, clipboard, _, transport, _) = makeModel(clipboardText: "23h20m48.3s +61°12′06″")
        var quickGoOpened = 0
        var huds: [HUDBanner] = []
        model.onShowQuickGo = { quickGoOpened += 1 }
        model.onShowHUD = { huds.append($0) }

        model.pasteAndGo(fromGlobalShortcut: true)
        XCTAssertEqual(clipboard.readCount, 1)
        XCTAssertEqual(quickGoOpened, 0)

        try await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertTrue(transport.recordedPaths.contains("/api/main/focus"))
        XCTAssertEqual(huds.last?.kind, .success)

        // Ambiguous clipboard opens Quick Go instead of executing silently
        clipboard.content = "12.5, 45.3"
        model.pasteAndGo(fromGlobalShortcut: true)
        XCTAssertEqual(quickGoOpened, 1)
        XCTAssertEqual(model.ambiguousCandidates.count, 2)
    }

    func testExternalURIConfirmationPoliciesAndRateLimiting() async throws {
        let (model, _, _, transport, _) = makeModel()
        var confirmations: [PendingURIConfirmation] = []
        var huds: [HUDBanner] = []
        model.onShowURIConfirmation = { confirmations.append($0) }
        model.onShowHUD = { huds.append($0) }

        // Time link defaults to .confirm -> must NOT execute until confirmed
        let timeURL = URL(string: "stellarium://time?utc=2026-12-16T22%3A00%3A00Z")!
        model.handleIncomingURL(timeURL, now: Date(timeIntervalSince1970: 1000))
        XCTAssertEqual(confirmations.count, 1)
        XCTAssertFalse(transport.recordedPaths.contains("/api/main/time"))

        model.confirmPendingURI()
        try await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertTrue(transport.recordedPaths.contains("/api/main/time"))

        // Object link defaults to .allow
        let objURL = URL(string: "stellarium://object/M31")!
        model.handleIncomingURL(objURL, now: Date(timeIntervalSince1970: 1001))
        try await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertTrue(transport.recordedPaths.contains("/api/objects/find"))

        // Rapid burst > 10 URIs within 2 seconds triggers rate limit
        for i in 0..<12 {
            let u = URL(string: "stellarium://goto?ra=\(100 + i)&dec=20")!
            model.handleIncomingURL(u, now: Date(timeIntervalSince1970: 2000 + Double(i) * 0.05))
        }
        XCTAssertTrue(huds.contains { $0.title == "Rate Limit Exceeded" })
    }

    func testHistoryDisableAndClear() async throws {
        let (model, _, _, _, _) = makeModel()
        model.preferences.historyEnabled = false
        model.inputText = "350.20125, 61.201667"
        model.go()
        try await Task.sleep(nanoseconds: 80_000_000)
        XCTAssertEqual(model.history.entries.count, 0)

        model.preferences.historyEnabled = true
        model.go()
        try await Task.sleep(nanoseconds: 80_000_000)
        XCTAssertEqual(model.history.entries.count, 1)

        model.history.clear()
        XCTAssertEqual(model.history.entries.count, 0)
    }

    func testStartupCLIHelpVersionFlagsAndWelcomeDefault() {
        // Default launch produces banner with URI protocol and examples
        let normal = AppStartupCLI.parse(arguments: ["StellariumBridgeApp"])
        guard case let .launch(defaultFlags, banner) = normal else {
            return XCTFail("Expected .launch")
        }
        XCTAssertFalse(defaultFlags.noWelcome)
        XCTAssertFalse(defaultFlags.openQuickGo)
        XCTAssertTrue(banner.contains("stellarium://goto?"))
        XCTAssertTrue(banner.contains("stellarium://object/"))
        XCTAssertTrue(banner.contains("stellarium://launch"))

        // --help and -h print CLI arguments & exit without launching GUI
        for helpFlag in ["--help", "-h"] {
            let action = AppStartupCLI.parse(arguments: ["StellariumBridgeApp", helpFlag])
            guard case let .printHelp(help) = action else {
                return XCTFail("Expected .printHelp for \(helpFlag)")
            }
            XCTAssertTrue(help.contains("--no-welcome"))
            XCTAssertTrue(help.contains("--quick-go"))
            XCTAssertTrue(help.contains("stellarium-bridge"))
            XCTAssertTrue(help.contains("--dry-run"))
        }

        // --version
        XCTAssertEqual(
            AppStartupCLI.parse(arguments: ["StellariumBridgeApp", "--version"]),
            .printVersion("Stellarium Bridge \(AppStartupCLI.appVersion)")
        )

        // --no-welcome & --quick-go
        let flagged = AppStartupCLI.parse(arguments: ["StellariumBridgeApp", "--no-welcome", "--quick-go"])
        guard case let .launch(parsedFlags, _) = flagged else {
            return XCTFail("Expected .launch")
        }
        XCTAssertTrue(parsedFlags.noWelcome)
        XCTAssertTrue(parsedFlags.openQuickGo)

        // showWelcomeOnStartup defaults to true
        let (model, _, _, _, _) = makeModel()
        XCTAssertTrue(model.preferences.showWelcomeOnStartup)
    }
}
