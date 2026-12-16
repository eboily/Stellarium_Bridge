import Foundation
import CelestialCoordinates

/// Stellarium pointing/movement strategy.
public enum MovementMode: String, Sendable, Hashable, Codable, CaseIterable {
    /// `POST /api/main/focus` (`StelMovementMgr::moveToJ2000` smooth slew).
    case smoothFocus = "smooth_focus"
    /// `POST /api/main/view` (`StelMovementMgr::setViewDirectionJ2000` instant center).
    case instantView = "instant_view"

    public var displayName: String {
        switch self {
        case .smoothFocus: return "Smooth Slew (/api/main/focus)"
        case .instantView: return "Instant Center (/api/main/view)"
        }
    }
}

/// Object centering mode on `POST /api/main/focus`.
public enum ObjectSelectionMode: String, Sendable, Hashable, Codable {
    case center
    case zoom
    case mark
}

/// Decoded subset of `GET /api/main/status`.
public struct StellariumStatus: Sendable, Equatable, Codable {
    public struct LocationInfo: Sendable, Equatable, Codable {
        public let name: String?
        public let planet: String?
        public let latitude: Double?
        public let longitude: Double?
        public let altitude: Double?
    }

    public struct TimeInfo: Sendable, Equatable, Codable {
        public let jday: Double?
        public let utc: String?
        public let local: String?
        public let isTimeNow: Bool?
        public let timerate: Double?
    }

    public struct ViewInfo: Sendable, Equatable, Codable {
        public let fov: Double?
    }

    public let location: LocationInfo?
    public let time: TimeInfo?
    public let selectioninfo: String?
    public let view: ViewInfo?
}

/// Decoded `GET /api/main/view` direction vectors.
/// Handles both string-encoded `"[x,y,z]"` (documented in Stellarium OpenAPI 1.1.4) and raw `[x,y,z]` arrays.
public struct StellariumViewVectors: Sendable, Equatable {
    public let j2000: UnitVector3D?
    public let jNow: UnitVector3D?
    public let altAz: UnitVector3D?

    public init(j2000: UnitVector3D?, jNow: UnitVector3D?, altAz: UnitVector3D?) {
        self.j2000 = j2000
        self.jNow = jNow
        self.altAz = altAz
    }

    public static func decode(from data: Data) throws -> StellariumViewVectors {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw StellariumClientError.invalidResponse("Expected JSON object from /api/main/view.")
        }
        return StellariumViewVectors(
            j2000: try parseVectorField(obj["j2000"]),
            jNow: try parseVectorField(obj["jNow"]),
            altAz: try parseVectorField(obj["altAz"])
        )
    }

    private static func parseVectorField(_ raw: Any?) throws -> UnitVector3D? {
        guard let raw else { return nil }
        if let arr = raw as? [Double], arr.count == 3 {
            return UnitVector3D(x: arr[0], y: arr[1], z: arr[2])
        }
        if let numArr = raw as? [NSNumber], numArr.count == 3 {
            return UnitVector3D(x: numArr[0].doubleValue, y: numArr[1].doubleValue, z: numArr[2].doubleValue)
        }
        if let str = raw as? String {
            guard let strData = str.data(using: .utf8),
                  let parsed = try? JSONSerialization.jsonObject(with: strData) as? [NSNumber],
                  parsed.count == 3 else {
                throw StellariumClientError.invalidResponse("Malformed vector string '\(str)' in /api/main/view.")
            }
            return UnitVector3D(x: parsed[0].doubleValue, y: parsed[1].doubleValue, z: parsed[2].doubleValue)
        }
        throw StellariumClientError.invalidResponse("Unexpected vector JSON type in /api/main/view.")
    }
}

/// Outcome of a coordinated navigation operation, explicitly capturing partial completion.
public struct NavigationResult: Sendable, Equatable {
    public let requestedJ2000: EquatorialCoordinate
    public let movementApplied: Bool
    public let fovApplied: Bool
    public let partialError: StellariumClientError?
    public let verifiedJ2000: EquatorialCoordinate?
    public let angularErrorArcseconds: Double?

    public var fullySucceeded: Bool {
        movementApplied && partialError == nil
    }
}

/// Julian Date conversion utility matching Stellarium's `StelCore` JD scale (J2000.0 = 2451545.0).
public enum JulianDate {
    private static let unixEpochJD = 2440587.5

    public static func from(date: Date) -> Double {
        unixEpochJD + date.timeIntervalSince1970 / 86_400.0
    }
}

/// Typed errors produced by `StellariumClient` and `StellariumNavigator`.
public enum StellariumClientError: Error, Sendable, Equatable, LocalizedError {
    case invalidEndpoint(String)
    case authenticationRequired
    case authenticationFailed
    case connectionRefused(String)
    case timeout
    case redirectBlocked(statusCode: Int)
    case httpError(statusCode: Int, body: String)
    case invalidResponse(String)
    case objectNotFound(String)
    case readinessTimedOut(seconds: TimeInterval)
    case transportFailure(String)
    case unsupportedTransformation(String)

    public var errorDescription: String? {
        switch self {
        case let .invalidEndpoint(detail):
            return "Invalid Stellarium endpoint: \(detail)"
        case .authenticationRequired:
            return "Stellarium Remote Control requires a password (HTTP 401)."
        case .authenticationFailed:
            return "Stellarium Remote Control rejected the configured password (HTTP 401)."
        case let .connectionRefused(detail):
            return "Could not connect to Stellarium Remote Control: \(detail)"
        case .timeout:
            return "Timed out waiting for Stellarium Remote Control."
        case let .redirectBlocked(code):
            return "Blocked unexpected HTTP redirect (\(code)) from Stellarium endpoint."
        case let .httpError(code, body):
            return "Stellarium API returned HTTP \(code)\(body.isEmpty ? "" : ": \(body)")."
        case let .invalidResponse(detail):
            return "Invalid response from Stellarium API: \(detail)"
        case let .objectNotFound(name):
            return "Celestial object '\(name)' was not found in Stellarium."
        case let .readinessTimedOut(seconds):
            return "Stellarium Remote Control did not become ready within \(Int(seconds))s."
        case let .transportFailure(detail):
            return "HTTP transport failure: \(detail)"
        case let .unsupportedTransformation(detail):
            return detail
        }
    }
}
