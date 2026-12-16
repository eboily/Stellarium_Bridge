import Foundation
import CelestialCoordinates

/// Strict RFC 3986 parser and validator for `stellarium://` and `stellarium-bridge://` URIs.
///
/// Key guarantees:
/// - Bounded input size (default 8,192 bytes)
/// - Decodes `%XX` escapes **exactly once**
/// - Never converts `+` into a space in query strings
/// - Rejects duplicate parameters, unexpected authority userinfo/port, fragments, and unknown parameters
/// - Never depends on local user formatting or frame preferences
public struct StellariumURIParser: Sendable {
    public static let defaultMaxURIBytes = 8_192
    public static let maxLabelLength = 128
    public static let maxObjectNameLength = 256
    public static let maxFOVDegrees = 235.0

    public let maxURIBytes: Int
    private let coordinateParser = CoordinateParser()

    public init(maxURIBytes: Int = StellariumURIParser.defaultMaxURIBytes) {
        self.maxURIBytes = maxURIBytes
    }

    public func parse(_ url: URL) throws -> StellariumCommand {
        try parse(url.absoluteString)
    }

    public func parse(_ rawURI: String) throws -> StellariumCommand {
        let trimmed = rawURI.trimmingCharacters(in: .whitespacesAndNewlines)
        let bytes = trimmed.utf8.count
        guard bytes > 0 else {
            throw StellariumURIError.malformedURI("URI is empty.")
        }
        guard bytes <= maxURIBytes else {
            throw StellariumURIError.inputTooLarge(bytes: bytes, limit: maxURIBytes)
        }

        // Reject control characters or raw whitespace
        for scalar in trimmed.unicodeScalars {
            if scalar.value < 0x20 || scalar.value == 0x7F || CharacterSet.whitespacesAndNewlines.contains(scalar) {
                throw StellariumURIError.malformedURI("URI contains invalid whitespace or control character.")
            }
        }

        // Split scheme "://"
        guard let schemeSep = trimmed.range(of: "://") else {
            throw StellariumURIError.malformedURI("Expected 'scheme://' prefix.")
        }
        let rawScheme = String(trimmed[..<schemeSep.lowerBound]).lowercased()
        guard let scheme = StellariumURIScheme(rawValue: rawScheme) else {
            throw StellariumURIError.unsupportedScheme(rawScheme)
        }

        let afterScheme = String(trimmed[schemeSep.upperBound...])

        // Reject fragments
        if afterScheme.contains("#") {
            throw StellariumURIError.unexpectedFragment
        }

        // Split query
        let hierPart: String
        let rawQuery: String?
        if let qIdx = afterScheme.firstIndex(of: "?") {
            hierPart = String(afterScheme[..<qIdx])
            rawQuery = String(afterScheme[afterScheme.index(after: qIdx)...])
        } else {
            hierPart = afterScheme
            rawQuery = nil
        }

        // Split authority and path
        let rawAuthority: String
        let rawPath: String
        if let slashIdx = hierPart.firstIndex(of: "/") {
            rawAuthority = String(hierPart[..<slashIdx])
            rawPath = String(hierPart[slashIdx...])
        } else {
            rawAuthority = hierPart
            rawPath = ""
        }

        // Validate authority (must be command name only, no userinfo or port)
        guard !rawAuthority.isEmpty else {
            throw StellariumURIError.malformedURI("Missing authority/command.")
        }
        if rawAuthority.contains("@") || rawAuthority.contains(":") {
            throw StellariumURIError.unexpectedAuthorityComponent("Authority '\(rawAuthority)' must not contain userinfo or port.")
        }
        if rawAuthority.contains("%") {
            throw StellariumURIError.unexpectedAuthorityComponent("Command authority must not contain percent-encoding.")
        }
        let commandName = rawAuthority.lowercased()
        guard commandName.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }) else {
            throw StellariumURIError.unsupportedCommand(commandName)
        }

        // Parse path segments (percent-decoded once)
        let pathSegments = try parsePathSegments(rawPath)

        // Parse query parameters strictly (no '+' -> ' ', reject duplicates)
        let params = try parseQueryParameters(rawQuery)

        // Validate optional protocol version `v`
        let version: Int
        if let vRaw = params["v"] {
            if vRaw == "1" {
                version = 1
            } else {
                throw StellariumURIError.unsupportedVersion(vRaw)
            }
        } else {
            version = 1
        }

        switch commandName {
        case "goto":
            return .goto(try parseGoto(scheme: scheme, version: version, pathSegments: pathSegments, params: params))
        case "object":
            return .object(try parseObject(scheme: scheme, version: version, pathSegments: pathSegments, params: params))
        case "launch":
            return .launch(try parseLaunch(scheme: scheme, version: version, pathSegments: pathSegments, params: params))
        case "time":
            return .time(try parseTime(scheme: scheme, version: version, pathSegments: pathSegments, params: params))
        case "location":
            return .location(try parseLocation(scheme: scheme, version: version, pathSegments: pathSegments, params: params))
        case "paste":
            return .paste(try parsePaste(scheme: scheme, version: version, pathSegments: pathSegments, params: params))
        default:
            throw StellariumURIError.unsupportedCommand(commandName)
        }
    }

    // MARK: - Command Parsers

    private func parseGoto(
        scheme: StellariumURIScheme,
        version: Int,
        pathSegments: [String],
        params: [String: String]
    ) throws -> GotoCommand {
        guard pathSegments.isEmpty else {
            throw StellariumURIError.malformedURI("'goto' does not accept path segments.")
        }
        let allowed: Set<String> = ["v", "ra", "dec", "frame", "fov", "coords", "name", "label"]
        try rejectUnknownParameters(params, allowed: allowed)

        if params["name"] != nil && params["label"] != nil {
            throw StellariumURIError.conflictingParameters("'name' and 'label' cannot both be specified.")
        }
        let label = try sanitizeOptionalText(params["name"] ?? params["label"], parameter: params["name"] != nil ? "name" : "label", maxLen: Self.maxLabelLength)

        let fov: Double?
        if let fovRaw = params["fov"] {
            fov = try parseBoundedDouble(fovRaw, parameter: "fov", min: 0.0, minExclusive: true, max: Self.maxFOVDegrees)
        } else {
            fov = nil
        }

        let hasRA = params["ra"] != nil
        let hasDec = params["dec"] != nil
        let hasCoords = params["coords"] != nil

        if hasCoords && (hasRA || hasDec) {
            throw StellariumURIError.conflictingParameters("'coords' is mutually exclusive with 'ra' and 'dec'.")
        }

        if hasCoords {
            if params["frame"] != nil {
                // Allow explicit frame only if it matches/overrides cleanly
            }
            let rawCoords = params["coords"]!
            guard !rawCoords.isEmpty else {
                throw StellariumURIError.missingRequiredParameter("coords")
            }
            let explicitFrame: ReferenceFrame?
            if let frameRaw = params["frame"] {
                explicitFrame = try parseProtocolFrame(frameRaw)
            } else {
                explicitFrame = nil
            }

            let opts = ParseOptions(
                defaultFrame: explicitFrame ?? .fk5J2000,
                unlabeledDecimalRAPolicy: .ambiguous,
                rangePolicy: .strict,
                wrapExactUpperBound: false,
                allowDecimalComma: false,
                allowAmateurFITSKeywords: false
            )
            let outcome: ParseOutcome
            do {
                outcome = try coordinateParser.parse(rawCoords, options: opts)
            } catch let err as CoordinateError {
                throw StellariumURIError.invalidParameterValue(parameter: "coords", detail: err.localizedDescription)
            }

            switch outcome {
            case let .resolved(candidate):
                let finalCoord: EquatorialCoordinate
                if let explicit = explicitFrame, candidate.coordinate.frame != explicit {
                    finalCoord = try EquatorialCoordinate(
                        raDegrees: candidate.coordinate.raDegrees,
                        decDegrees: candidate.coordinate.decDegrees,
                        frame: explicit,
                        frameIsAssumed: false,
                        rangePolicy: .strict,
                        wrapExactUpperBound: false
                    )
                } else {
                    finalCoord = candidate.coordinate
                }
                return GotoCommand(
                    scheme: scheme,
                    version: version,
                    coordinate: finalCoord,
                    fovDegrees: fov,
                    label: label,
                    sourceRawCoords: rawCoords
                )
            case let .ambiguous(_, _, diagnostics):
                throw StellariumURIError.ambiguousCoordinates(diagnostics.joined(separator: " "))
            }
        }

        guard hasRA else {
            throw StellariumURIError.missingRequiredParameter("ra")
        }
        guard hasDec else {
            throw StellariumURIError.missingRequiredParameter("dec")
        }

        let raVal = try parseStrictDecimalParameter(params["ra"]!, parameter: "ra")
        let decVal = try parseStrictDecimalParameter(params["dec"]!, parameter: "dec")

        guard raVal >= 0.0 && raVal < 360.0 else {
            throw StellariumURIError.valueOutOfRange(parameter: "ra", detail: "RA must be in [0, 360).")
        }
        guard decVal >= -90.0 && decVal <= 90.0 else {
            throw StellariumURIError.valueOutOfRange(parameter: "dec", detail: "Dec must be in [-90, 90].")
        }

        let frame: ReferenceFrame
        let frameIsAssumed: Bool
        if let frameRaw = params["frame"] {
            frame = try parseProtocolFrame(frameRaw)
            frameIsAssumed = false
        } else {
            frame = .fk5J2000
            frameIsAssumed = true
        }

        let coord = try EquatorialCoordinate(
            raDegrees: raVal,
            decDegrees: decVal,
            frame: frame,
            frameIsAssumed: frameIsAssumed,
            rangePolicy: .strict,
            wrapExactUpperBound: false
        )
        return GotoCommand(
            scheme: scheme,
            version: version,
            coordinate: coord,
            fovDegrees: fov,
            label: label,
            sourceRawCoords: nil
        )
    }

    private func parseObject(
        scheme: StellariumURIScheme,
        version: Int,
        pathSegments: [String],
        params: [String: String]
    ) throws -> ObjectCommand {
        let allowed: Set<String> = ["v", "name", "mode", "fov"]
        try rejectUnknownParameters(params, allowed: allowed)

        let rawName: String
        if !pathSegments.isEmpty {
            guard pathSegments.count == 1 else {
                throw StellariumURIError.malformedURI("Object identifier containing '/' must percent-encode slashes as '%2F' in a single path segment.")
            }
            if params["name"] != nil {
                throw StellariumURIError.conflictingParameters("Object name cannot be passed in both path and 'name' query parameter.")
            }
            rawName = pathSegments[0]
        } else if let qName = params["name"] {
            rawName = qName
        } else {
            throw StellariumURIError.missingRequiredParameter("object name")
        }

        guard let cleanName = try sanitizeOptionalText(rawName, parameter: "name", maxLen: Self.maxObjectNameLength),
              !cleanName.isEmpty else {
            throw StellariumURIError.missingRequiredParameter("object name")
        }

        let mode: ObjectFocusMode
        if let modeRaw = params["mode"] {
            guard let parsedMode = ObjectFocusMode(rawValue: modeRaw.lowercased()) else {
                throw StellariumURIError.invalidParameterValue(parameter: "mode", detail: "Expected 'center', 'zoom', or 'mark'.")
            }
            mode = parsedMode
        } else {
            mode = .center
        }

        let fov: Double?
        if let fovRaw = params["fov"] {
            fov = try parseBoundedDouble(fovRaw, parameter: "fov", min: 0.0, minExclusive: true, max: Self.maxFOVDegrees)
        } else {
            fov = nil
        }

        return ObjectCommand(scheme: scheme, version: version, name: cleanName, mode: mode, fovDegrees: fov)
    }

    private func parseLaunch(
        scheme: StellariumURIScheme,
        version: Int,
        pathSegments: [String],
        params: [String: String]
    ) throws -> LaunchCommand {
        guard pathSegments.isEmpty else {
            throw StellariumURIError.malformedURI("'launch' does not accept path segments.")
        }
        try rejectUnknownParameters(params, allowed: ["v"])
        return LaunchCommand(scheme: scheme, version: version)
    }

    private func parseTime(
        scheme: StellariumURIScheme,
        version: Int,
        pathSegments: [String],
        params: [String: String]
    ) throws -> TimeCommand {
        guard pathSegments.isEmpty else {
            throw StellariumURIError.malformedURI("'time' does not accept path segments.")
        }
        try rejectUnknownParameters(params, allowed: ["v", "utc"])
        guard let utcRaw = params["utc"], !utcRaw.isEmpty else {
            throw StellariumURIError.missingRequiredParameter("utc")
        }

        // Strict RFC 3339 UTC timestamp ending in Z
        let pattern = #"^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(?:\.\d{1,6})?Z$"#
        guard utcRaw.range(of: pattern, options: .regularExpression) != nil else {
            throw StellariumURIError.invalidParameterValue(parameter: "utc", detail: "Must be RFC 3339 UTC ending in 'Z'.")
        }

        let formatterWithFrac = ISO8601DateFormatter()
        formatterWithFrac.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let formatterBasic = ISO8601DateFormatter()
        formatterBasic.formatOptions = [.withInternetDateTime]

        guard let date = formatterWithFrac.date(from: utcRaw) ?? formatterBasic.date(from: utcRaw) else {
            throw StellariumURIError.invalidParameterValue(parameter: "utc", detail: "Invalid calendar date or time.")
        }
        return TimeCommand(scheme: scheme, version: version, utcDate: date, canonicalUTCTimestamp: utcRaw)
    }

    private func parseLocation(
        scheme: StellariumURIScheme,
        version: Int,
        pathSegments: [String],
        params: [String: String]
    ) throws -> LocationCommand {
        guard pathSegments.isEmpty else {
            throw StellariumURIError.malformedURI("'location' does not accept path segments.")
        }
        try rejectUnknownParameters(params, allowed: ["v", "lat", "lon", "alt", "name", "planet"])
        guard let latRaw = params["lat"] else { throw StellariumURIError.missingRequiredParameter("lat") }
        guard let lonRaw = params["lon"] else { throw StellariumURIError.missingRequiredParameter("lon") }

        let lat = try parseBoundedDouble(latRaw, parameter: "lat", min: -90.0, minExclusive: false, max: 90.0)
        let lon = try parseBoundedDouble(lonRaw, parameter: "lon", min: -180.0, minExclusive: false, max: 180.0)
        let alt: Double?
        if let altRaw = params["alt"] {
            alt = try parseBoundedDouble(altRaw, parameter: "alt", min: -12_000.0, minExclusive: false, max: 1_000_000.0)
        } else {
            alt = nil
        }
        let name = try sanitizeOptionalText(params["name"], parameter: "name", maxLen: Self.maxLabelLength)
        let planet = try sanitizeOptionalText(params["planet"], parameter: "planet", maxLen: 64)

        return LocationCommand(
            scheme: scheme,
            version: version,
            latitudeDegrees: lat,
            longitudeDegrees: lon,
            altitudeMeters: alt,
            name: name,
            planet: planet
        )
    }

    private func parsePaste(
        scheme: StellariumURIScheme,
        version: Int,
        pathSegments: [String],
        params: [String: String]
    ) throws -> PasteCommand {
        guard pathSegments.isEmpty else {
            throw StellariumURIError.malformedURI("'paste' does not accept path segments.")
        }
        try rejectUnknownParameters(params, allowed: ["v"])
        return PasteCommand(scheme: scheme, version: version)
    }

    // MARK: - Low-Level RFC 3986 Scanners

    private func parsePathSegments(_ rawPath: String) throws -> [String] {
        guard !rawPath.isEmpty else { return [] }
        // Strip single leading "/"
        let body = rawPath.hasPrefix("/") ? String(rawPath.dropFirst()) : rawPath
        if body.isEmpty {
            return [""] // triggers missing object name on `stellarium://object/`
        }
        let rawSegments = body.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        return try rawSegments.map { try decodePercentOnce($0) }
    }

    private func parseQueryParameters(_ rawQuery: String?) throws -> [String: String] {
        guard let rawQuery else { return [:] }
        if rawQuery.isEmpty { return [:] }

        var result: [String: String] = [:]
        let pairs = rawQuery.split(separator: "&", omittingEmptySubsequences: false)
        for pairSub in pairs {
            let pair = String(pairSub)
            guard !pair.isEmpty else {
                throw StellariumURIError.malformedURI("Empty query parameter segment.")
            }
            guard let eqIdx = pair.firstIndex(of: "=") else {
                throw StellariumURIError.malformedURI("Query parameter '\(pair)' is missing '='.")
            }
            let rawKey = String(pair[..<eqIdx])
            let rawVal = String(pair[pair.index(after: eqIdx)...])
            let key = try decodePercentOnce(rawKey).lowercased()
            guard !key.isEmpty else {
                throw StellariumURIError.malformedURI("Empty query parameter name.")
            }
            if result[key] != nil {
                throw StellariumURIError.duplicateParameter(key)
            }
            let val = try decodePercentOnce(rawVal)
            result[key] = val
        }
        return result
    }

    /// Decodes `%XX` escapes **exactly once**, without translating `+` to space.
    private func decodePercentOnce(_ raw: String) throws -> String {
        let bytes = Array(raw.utf8)
        var outBytes: [UInt8] = []
        outBytes.reserveCapacity(bytes.count)
        var i = 0
        while i < bytes.count {
            if bytes[i] == 0x25 { // '%'
                guard i + 2 < bytes.count,
                      let hi = hexValue(bytes[i + 1]),
                      let lo = hexValue(bytes[i + 2]) else {
                    throw StellariumURIError.malformedPercentEncoding("Invalid % escape in '\(raw)'.")
                }
                outBytes.append((hi << 4) | lo)
                i += 3
            } else {
                outBytes.append(bytes[i])
                i += 1
            }
        }
        guard let decoded = String(bytes: outBytes, encoding: .utf8) else {
            throw StellariumURIError.malformedPercentEncoding("Decoded bytes are not valid UTF-8.")
        }
        return decoded
    }

    private func hexValue(_ byte: UInt8) -> UInt8? {
        switch byte {
        case 0x30...0x39: return byte - 0x30
        case 0x41...0x46: return byte - 0x41 + 10
        case 0x61...0x66: return byte - 0x61 + 10
        default: return nil
        }
    }

    private func rejectUnknownParameters(_ params: [String: String], allowed: Set<String>) throws {
        for key in params.keys.sorted() {
            if !allowed.contains(key) {
                throw StellariumURIError.unsupportedParameter(key)
            }
        }
    }

    private func parseProtocolFrame(_ raw: String) throws -> ReferenceFrame {
        switch raw.trimmingCharacters(in: .whitespaces).lowercased() {
        case "j2000":
            return .fk5J2000
        case "icrs":
            return .icrs
        default:
            throw StellariumURIError.unsupportedFrame(raw)
        }
    }

    private func parseStrictDecimalParameter(_ raw: String, parameter: String) throws -> Double {
        let pattern = #"^[+-]?(?:\d+(?:\.\d+)?|\.\d+)$"#
        guard raw.range(of: pattern, options: .regularExpression) != nil,
              let val = Double(raw),
              val.isFinite else {
            throw StellariumURIError.invalidParameterValue(parameter: parameter, detail: "Expected finite decimal number, got '\(raw)'.")
        }
        return val
    }

    private func parseBoundedDouble(
        _ raw: String,
        parameter: String,
        min: Double,
        minExclusive: Bool,
        max: Double
    ) throws -> Double {
        let val = try parseStrictDecimalParameter(raw, parameter: parameter)
        let minOK = minExclusive ? (val > min) : (val >= min)
        guard minOK && val <= max else {
            let bracket = minExclusive ? "(" : "["
            throw StellariumURIError.valueOutOfRange(parameter: parameter, detail: "Expected value in \(bracket)\(min), \(max)], got \(val).")
        }
        return val
    }

    private func sanitizeOptionalText(_ raw: String?, parameter: String, maxLen: Int) throws -> String? {
        guard let raw else { return nil }
        for scalar in raw.unicodeScalars {
            if scalar.value < 0x20 || scalar.value == 0x7F {
                throw StellariumURIError.invalidParameterValue(parameter: parameter, detail: "Contains forbidden control characters.")
            }
        }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        guard trimmed.count <= maxLen else {
            throw StellariumURIError.valueOutOfRange(parameter: parameter, detail: "Exceeds maximum length of \(maxLen) characters.")
        }
        return trimmed
    }
}
