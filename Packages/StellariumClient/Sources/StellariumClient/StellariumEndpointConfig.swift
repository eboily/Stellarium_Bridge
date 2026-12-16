import Foundation

/// Validated connection configuration for a Stellarium Remote Control endpoint.
public struct StellariumEndpointConfig: Sendable, Hashable {
    public let host: String
    public let port: Int
    public let timeoutSeconds: TimeInterval

    public init(
        host: String = "127.0.0.1",
        port: Int = 8090,
        timeoutSeconds: TimeInterval = 5.0
    ) throws {
        let trimmedHost = host.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedHost.isEmpty else {
            throw StellariumClientError.invalidEndpoint("Host cannot be empty.")
        }
        guard !trimmedHost.contains("://"),
              !trimmedHost.contains("/"),
              !trimmedHost.contains("?"),
              !trimmedHost.contains("#"),
              !trimmedHost.contains("@"),
              !trimmedHost.contains(where: { $0.isWhitespace }) else {
            throw StellariumClientError.invalidEndpoint("Host '\(trimmedHost)' contains forbidden URL characters.")
        }
        guard (1...65535).contains(port) else {
            throw StellariumClientError.invalidEndpoint("Port \(port) must be between 1 and 65535.")
        }
        guard timeoutSeconds > 0 && timeoutSeconds.isFinite else {
            throw StellariumClientError.invalidEndpoint("Timeout must be a positive finite number.")
        }
        self.host = trimmedHost
        self.port = port
        self.timeoutSeconds = timeoutSeconds
    }

    /// True if the destination is a local loopback interface.
    public var isLoopback: Bool {
        let lower = host.lowercased()
        return lower == "127.0.0.1" || lower == "localhost" || lower == "::1" || lower == "[::1]"
    }

    /// Base HTTP URL (`http://<host>:<port>`).
    public var baseURL: URL {
        let formattedHost = (host.contains(":") && !host.hasPrefix("[")) ? "[\(host)]" : host
        var comps = URLComponents()
        comps.scheme = "http"
        comps.host = formattedHost
        comps.port = port
        return comps.url!
    }
}
