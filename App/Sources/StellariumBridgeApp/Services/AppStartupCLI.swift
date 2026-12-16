import Foundation

/// Parsed command-line options accepted by `StellariumBridgeApp` on startup.
public struct AppLaunchFlags: Sendable, Equatable {
    public var noWelcome: Bool
    public var openQuickGo: Bool

    public init(noWelcome: Bool = false, openQuickGo: Bool = false) {
        self.noWelcome = noWelcome
        self.openQuickGo = openQuickGo
    }
}

/// Startup decision produced before starting the SwiftUI/AppKit run loop.
public enum AppStartupAction: Sendable, Equatable {
    case printHelp(String)
    case printVersion(String)
    case launch(AppLaunchFlags, banner: String)
}

/// Parses launch arguments for `StellariumBridgeApp` and builds the startup URI banner and `--help` output.
public enum AppStartupCLI {
    public static let appVersion = "0.1.0"

    public static let startupBannerText = """
    Stellarium Bridge \(appVersion) — URI Protocol & Usage Examples
    Schemes: stellarium:// (portable) · stellarium-bridge:// (local bridge)

    Supported URI Commands:
      goto      stellarium://goto?ra=350.20125&dec=61.201667&frame=j2000&fov=2
                stellarium://goto?coords=23%3A20%3A48.3%20%2B61%3A12%3A06
      object    stellarium://object/NGC7635?mode=zoom
                stellarium://object/C%2F2023%20A3
      launch    stellarium://launch
      time      stellarium://time?utc=2026-12-16T22%3A00%3A00Z   (confirmation prompt)
      location  stellarium://location?lat=45.5&lon=-73.6        (confirmation prompt)
      paste     stellarium-bridge://paste                       (confirmation prompt)

    Examples:
      open 'stellarium://goto?ra=350.20125&dec=61.201667&fov=2'
      open 'stellarium://object/M31?mode=zoom'
      stellarium-bridge --help
    """

    public static let helpText = """
    Stellarium Bridge \(appVersion) — Native macOS App & CLI Reference

    APP LAUNCH ARGUMENTS (StellariumBridgeApp):
      --help, -h         Display available app and CLI arguments and exit
      --version, -v      Display application version and exit
      --no-welcome       Launch into the menu bar without opening the startup URI window
      --quick-go         Open the Quick Go floating panel immediately on launch

    BUNDLED CLI (stellarium-bridge <subcommand> [arguments] [options]):
      SUBCOMMANDS:
        parse <coords>      Parse and normalize coordinates (never navigates)
        uri <coords>        Build canonical stellarium://goto URI (never navigates)
        goto <coords|uri>   Center Stellarium on coordinates or a stellarium://goto URI
        object <name>       Select and center Stellarium on a catalog object
        status              Probe Stellarium Remote Control connection and pointing
        launch              Launch Stellarium Desktop (macOS)

      CLI OPTIONS:
        --stdin             Read coordinate input from standard input
        --json              Emit machine-readable JSON output
        --host <host>       Remote Control host (env: STELLARIUM_BRIDGE_HOST, default: 127.0.0.1)
        --port <port>       Remote Control port (env: STELLARIUM_BRIDGE_PORT, default: 8090)
        --frame <frame>     Default frame when omitted (j2000 | icrs)
        --fov <degrees>     Field of view in degrees
        --ra-unit <policy>  Unlabeled decimal RA policy (ambiguous | deg | hours)
        --mode <mode>       smooth | instant (goto) or center | zoom | mark (object)
        --name <label>      Optional display label for generated URI
        --scheme <scheme>   stellarium | stellarium-bridge
        --verify            Verify pointing after centering
        --dry-run           Validate and print action without contacting Stellarium
        --wait              Wait for Remote Control readiness after launch
        --password-stdin    Read Remote Control password from stdin (env: STELLARIUM_BRIDGE_PASSWORD)
        --app-path <path>   Custom Stellarium.app path for launch
        --help, --version   Show help or version

    URI PROTOCOL EXAMPLES:
      open 'stellarium://goto?ra=350.20125&dec=61.201667&frame=j2000&fov=2'
      open 'stellarium://goto?coords=23%3A20%3A48.3%20%2B61%3A12%3A06'
      open 'stellarium://object/NGC7635?mode=zoom'
      open 'stellarium://object/C%2F2023%20A3'
      open 'stellarium://launch'
    """

    public static func parse(arguments: [String]) -> AppStartupAction {
        var flags = AppLaunchFlags()
        for arg in arguments.dropFirst() {
            switch arg {
            case "--help", "-h", "help":
                return .printHelp(helpText)
            case "--version", "-v":
                return .printVersion("Stellarium Bridge \(appVersion)")
            case "--no-welcome":
                flags.noWelcome = true
            case "--quick-go":
                flags.openQuickGo = true
            default:
                // Ignore macOS Launch Services / Xcode debug flags (e.g. -psn_..., -NSDocumentRevisionsDebugMode)
                break
            }
        }
        return .launch(flags, banner: startupBannerText)
    }
}
