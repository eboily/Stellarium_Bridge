import Foundation
import OSLog

/// Privacy-conscious logging wrapper using Apple `OSLog` with `.private` annotations
/// so raw clipboard strings, coordinate inputs, URIs, and credentials are redacted in unified logs.
public enum BridgeLogger {
    private static let subsystem = Bundle.main.bundleIdentifier ?? "io.github.eboily.stellarium-bridge"

    public static let app = Logger(subsystem: subsystem, category: "app")
    public static let parser = Logger(subsystem: subsystem, category: "parser")
    public static let uri = Logger(subsystem: subsystem, category: "uri")
    public static let network = Logger(subsystem: subsystem, category: "network")
    public static let security = Logger(subsystem: subsystem, category: "security")
}
