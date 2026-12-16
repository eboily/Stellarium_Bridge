import Foundation
import CelestialCoordinates

/// Supported custom URI schemes handled by the protocol and reference bridge.
public enum StellariumURIScheme: String, Sendable, Hashable, Codable, CaseIterable {
    case stellarium = "stellarium"
    case stellariumBridge = "stellarium-bridge"
}

/// Object centering behavior matching Stellarium Remote Control `/api/main/focus` modes.
public enum ObjectFocusMode: String, Sendable, Hashable, Codable, CaseIterable {
    case center
    case zoom
    case mark
}

/// Command parsed from a `stellarium://` or `stellarium-bridge://` URI.
public enum StellariumCommand: Sendable, Hashable {
    case goto(GotoCommand)
    case object(ObjectCommand)
    case launch(LaunchCommand)
    case time(TimeCommand)
    case location(LocationCommand)
    case paste(PasteCommand)

    public var commandName: String {
        switch self {
        case .goto: return "goto"
        case .object: return "object"
        case .launch: return "launch"
        case .time: return "time"
        case .location: return "location"
        case .paste: return "paste"
        }
    }

    public var scheme: StellariumURIScheme {
        switch self {
        case let .goto(c): return c.scheme
        case let .object(c): return c.scheme
        case let .launch(c): return c.scheme
        case let .time(c): return c.scheme
        case let .location(c): return c.scheme
        case let .paste(c): return c.scheme
        }
    }
}

public struct GotoCommand: Sendable, Hashable {
    public let scheme: StellariumURIScheme
    public let version: Int
    public let coordinate: EquatorialCoordinate
    public let fovDegrees: Double?
    public let label: String?
    public let sourceRawCoords: String?

    public init(
        scheme: StellariumURIScheme = .stellarium,
        version: Int = 1,
        coordinate: EquatorialCoordinate,
        fovDegrees: Double? = nil,
        label: String? = nil,
        sourceRawCoords: String? = nil
    ) {
        self.scheme = scheme
        self.version = version
        self.coordinate = coordinate
        self.fovDegrees = fovDegrees
        self.label = label
        self.sourceRawCoords = sourceRawCoords
    }
}

public struct ObjectCommand: Sendable, Hashable {
    public let scheme: StellariumURIScheme
    public let version: Int
    public let name: String
    public let mode: ObjectFocusMode
    public let fovDegrees: Double?

    public init(
        scheme: StellariumURIScheme = .stellarium,
        version: Int = 1,
        name: String,
        mode: ObjectFocusMode = .center,
        fovDegrees: Double? = nil
    ) {
        self.scheme = scheme
        self.version = version
        self.name = name
        self.mode = mode
        self.fovDegrees = fovDegrees
    }
}

public struct LaunchCommand: Sendable, Hashable {
    public let scheme: StellariumURIScheme
    public let version: Int

    public init(scheme: StellariumURIScheme = .stellarium, version: Int = 1) {
        self.scheme = scheme
        self.version = version
    }
}

public struct TimeCommand: Sendable, Hashable {
    public let scheme: StellariumURIScheme
    public let version: Int
    public let utcDate: Date
    public let canonicalUTCTimestamp: String

    public init(
        scheme: StellariumURIScheme = .stellarium,
        version: Int = 1,
        utcDate: Date,
        canonicalUTCTimestamp: String
    ) {
        self.scheme = scheme
        self.version = version
        self.utcDate = utcDate
        self.canonicalUTCTimestamp = canonicalUTCTimestamp
    }
}

public struct LocationCommand: Sendable, Hashable {
    public let scheme: StellariumURIScheme
    public let version: Int
    /// WGS84 latitude in degrees `[-90, 90]`.
    public let latitudeDegrees: Double
    /// WGS84 east-positive longitude in degrees `[-180, 180]`.
    public let longitudeDegrees: Double
    /// Optional altitude in metres above mean sea level.
    public let altitudeMeters: Double?
    public let name: String?
    public let planet: String?

    public init(
        scheme: StellariumURIScheme = .stellarium,
        version: Int = 1,
        latitudeDegrees: Double,
        longitudeDegrees: Double,
        altitudeMeters: Double? = nil,
        name: String? = nil,
        planet: String? = nil
    ) {
        self.scheme = scheme
        self.version = version
        self.latitudeDegrees = latitudeDegrees
        self.longitudeDegrees = longitudeDegrees
        self.altitudeMeters = altitudeMeters
        self.name = name
        self.planet = planet
    }
}

public struct PasteCommand: Sendable, Hashable {
    public let scheme: StellariumURIScheme
    public let version: Int

    public init(scheme: StellariumURIScheme = .stellariumBridge, version: Int = 1) {
        self.scheme = scheme
        self.version = version
    }
}

/// Typed errors for strict RFC 3986 and protocol-level URI parsing.
public enum StellariumURIError: Error, Sendable, Hashable, LocalizedError {
    case inputTooLarge(bytes: Int, limit: Int)
    case malformedURI(String)
    case unsupportedScheme(String)
    case unexpectedAuthorityComponent(String)
    case unexpectedFragment
    case unsupportedCommand(String)
    case unsupportedVersion(String)
    case malformedPercentEncoding(String)
    case duplicateParameter(String)
    case unsupportedParameter(String)
    case missingRequiredParameter(String)
    case conflictingParameters(String)
    case invalidParameterValue(parameter: String, detail: String)
    case valueOutOfRange(parameter: String, detail: String)
    case unsupportedFrame(String)
    case ambiguousCoordinates(String)

    public var errorCode: String {
        switch self {
        case .inputTooLarge: return "input_too_large"
        case .malformedURI: return "malformed_uri"
        case .unsupportedScheme: return "unsupported_scheme"
        case .unexpectedAuthorityComponent: return "unexpected_authority_component"
        case .unexpectedFragment: return "unexpected_fragment"
        case .unsupportedCommand: return "unsupported_command"
        case .unsupportedVersion: return "unsupported_version"
        case .malformedPercentEncoding: return "malformed_percent_encoding"
        case .duplicateParameter: return "duplicate_parameter"
        case .unsupportedParameter: return "unsupported_parameter"
        case .missingRequiredParameter: return "missing_required_parameter"
        case .conflictingParameters: return "conflicting_parameters"
        case .invalidParameterValue: return "invalid_parameter_value"
        case .valueOutOfRange: return "value_out_of_range"
        case .unsupportedFrame: return "unsupported_frame"
        case .ambiguousCoordinates: return "ambiguous_coordinates"
        }
    }

    public var errorDescription: String? {
        switch self {
        case let .inputTooLarge(bytes, limit):
            return "URI length (\(bytes) bytes) exceeds the \(limit)-byte limit."
        case let .malformedURI(detail):
            return "Malformed URI: \(detail)"
        case let .unsupportedScheme(scheme):
            return "Unsupported URI scheme '\(scheme)'."
        case let .unexpectedAuthorityComponent(detail):
            return "Unexpected authority component: \(detail)"
        case .unexpectedFragment:
            return "URI fragments (#...) are not permitted."
        case let .unsupportedCommand(cmd):
            return "Unsupported URI command '\(cmd)'."
        case let .unsupportedVersion(ver):
            return "Unsupported protocol version '\(ver)'."
        case let .malformedPercentEncoding(detail):
            return "Malformed percent encoding: \(detail)"
        case let .duplicateParameter(name):
            return "Duplicate query parameter '\(name)'."
        case let .unsupportedParameter(name):
            return "Unsupported query parameter '\(name)'."
        case let .missingRequiredParameter(name):
            return "Missing required parameter '\(name)'."
        case let .conflictingParameters(detail):
            return "Conflicting parameters: \(detail)"
        case let .invalidParameterValue(parameter, detail):
            return "Invalid value for '\(parameter)': \(detail)"
        case let .valueOutOfRange(parameter, detail):
            return "Value out of range for '\(parameter)': \(detail)"
        case let .unsupportedFrame(frame):
            return "Unsupported reference frame '\(frame)'."
        case let .ambiguousCoordinates(detail):
            return "Ambiguous coordinates in URI: \(detail)"
        }
    }
}
