import Foundation
import CelestialCoordinates

/// Canonical RFC 3986 serializer for `StellariumCommand` and `EquatorialCoordinate`.
public struct StellariumURISerializer: Sendable {
    public init() {}

    /// Serializes any `StellariumCommand` into its deterministic canonical URI string.
    public func serialize(_ command: StellariumCommand, includeVersion: Bool = false) -> String {
        switch command {
        case let .goto(cmd):
            var queryParts: [(String, String)] = [
                ("ra", formatNumber(cmd.coordinate.raDegrees, fractionDigits: 8)),
                ("dec", formatNumber(cmd.coordinate.decDegrees, fractionDigits: 8)),
                ("frame", cmd.coordinate.frame.protocolIdentifier)
            ]
            if let fov = cmd.fovDegrees {
                queryParts.append(("fov", formatNumber(fov, fractionDigits: 6)))
            }
            if let label = cmd.label {
                queryParts.append(("name", label))
            }
            if includeVersion || cmd.version != 1 {
                queryParts.append(("v", String(cmd.version)))
            }
            return buildURI(scheme: cmd.scheme, command: "goto", path: nil, query: queryParts)

        case let .object(cmd):
            var queryParts: [(String, String)] = []
            if cmd.mode != .center {
                queryParts.append(("mode", cmd.mode.rawValue))
            }
            if let fov = cmd.fovDegrees {
                queryParts.append(("fov", formatNumber(fov, fractionDigits: 6)))
            }
            if includeVersion || cmd.version != 1 {
                queryParts.append(("v", String(cmd.version)))
            }
            return buildURI(scheme: cmd.scheme, command: "object", path: cmd.name, query: queryParts)

        case let .launch(cmd):
            var queryParts: [(String, String)] = []
            if includeVersion || cmd.version != 1 {
                queryParts.append(("v", String(cmd.version)))
            }
            return buildURI(scheme: cmd.scheme, command: "launch", path: nil, query: queryParts)

        case let .time(cmd):
            var queryParts: [(String, String)] = [
                ("utc", cmd.canonicalUTCTimestamp)
            ]
            if includeVersion || cmd.version != 1 {
                queryParts.append(("v", String(cmd.version)))
            }
            return buildURI(scheme: cmd.scheme, command: "time", path: nil, query: queryParts)

        case let .location(cmd):
            var queryParts: [(String, String)] = [
                ("lat", formatNumber(cmd.latitudeDegrees, fractionDigits: 6)),
                ("lon", formatNumber(cmd.longitudeDegrees, fractionDigits: 6))
            ]
            if let alt = cmd.altitudeMeters {
                queryParts.append(("alt", formatNumber(alt, fractionDigits: 2)))
            }
            if let name = cmd.name {
                queryParts.append(("name", name))
            }
            if let planet = cmd.planet {
                queryParts.append(("planet", planet))
            }
            if includeVersion || cmd.version != 1 {
                queryParts.append(("v", String(cmd.version)))
            }
            return buildURI(scheme: cmd.scheme, command: "location", path: nil, query: queryParts)

        case let .paste(cmd):
            var queryParts: [(String, String)] = []
            if includeVersion || cmd.version != 1 {
                queryParts.append(("v", String(cmd.version)))
            }
            return buildURI(scheme: cmd.scheme, command: "paste", path: nil, query: queryParts)
        }
    }

    /// Convenience helper to serialize a parsed coordinate directly to a canonical `stellarium://goto` URI.
    public func serializeGoto(
        coordinate: EquatorialCoordinate,
        fovDegrees: Double? = nil,
        label: String? = nil,
        scheme: StellariumURIScheme = .stellarium
    ) -> String {
        serialize(.goto(GotoCommand(
            scheme: scheme,
            coordinate: coordinate,
            fovDegrees: fovDegrees,
            label: label
        )))
    }

    private func buildURI(
        scheme: StellariumURIScheme,
        command: String,
        path: String?,
        query: [(String, String)]
    ) -> String {
        var uri = "\(scheme.rawValue)://\(command)"
        if let path {
            uri += "/\(percentEncodeRFC3986(path))"
        }
        if !query.isEmpty {
            let encodedPairs = query.map { key, value in
                "\(percentEncodeRFC3986(key))=\(percentEncodeRFC3986(value))"
            }
            uri += "?\(encodedPairs.joined(separator: "&"))"
        }
        return uri
    }

    /// Encodes all bytes other than RFC 3986 unreserved characters (`ALPHA / DIGIT / "-" / "." / "_" / "~"`).
    /// Note: `/` and `+` and spaces are explicitly percent-encoded.
    private func percentEncodeRFC3986(_ string: String) -> String {
        let hexDigits: [Character] = Array("0123456789ABCDEF")
        var out = ""
        out.reserveCapacity(string.utf8.count)
        for byte in string.utf8 {
            let isUnreserved = (byte >= 0x41 && byte <= 0x5A) // A-Z
                || (byte >= 0x61 && byte <= 0x7A) // a-z
                || (byte >= 0x30 && byte <= 0x39) // 0-9
                || byte == 0x2D // -
                || byte == 0x2E // .
                || byte == 0x5F // _
                || byte == 0x7E // ~
            if isUnreserved {
                out.append(Character(UnicodeScalar(byte)))
            } else {
                out.append("%")
                out.append(hexDigits[Int(byte >> 4)])
                out.append(hexDigits[Int(byte & 0x0F)])
            }
        }
        return out
    }

    private func formatNumber(_ value: Double, fractionDigits: Int) -> String {
        let clean = (value == 0.0) ? 0.0 : value
        var s = String(format: "%.\(fractionDigits)f", locale: Locale(identifier: "en_US_POSIX"), clean)
        while s.last == "0" {
            s.removeLast()
        }
        if s.last == "." {
            s.removeLast()
        }
        return s
    }
}
