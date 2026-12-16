import Foundation

/// Unit of a numeric right ascension value.
public enum RAUnit: String, Sendable, Hashable, Codable {
    case degrees
    case hours
}

/// Policy for resolving unlabeled numeric decimal RA values in `[0, 24)` (e.g. `12.5, 45.3`).
public enum UnlabeledDecimalRAPolicy: String, Sendable, Hashable, Codable, CaseIterable {
    /// Return both degrees and hours interpretations and require explicit user selection.
    case ambiguous
    /// Interpret unlabeled decimal pairs as degrees when ambiguous, keeping the alternative visible.
    case preferDegrees
    /// Interpret unlabeled decimal pairs as hours when in `[0, 24)`, keeping the alternative visible.
    case preferHours
}

/// Range handling policy for parsed coordinates.
public enum RangePolicy: String, Sendable, Hashable, Codable, CaseIterable {
    /// Reject negative RA or RA > 360° (accepting exact 360° / 24h wrap to 0° if enabled).
    case strict
    /// Wrap RA modulo 360° into `[0, 360)`. Declination outside `[-90, +90]` is still rejected.
    case normalizeWrap
}

/// Classified syntax format of a parsed input.
public enum CoordinateFormat: String, Sendable, Hashable, Codable, CaseIterable {
    case decimalDegrees = "decimal_degrees"
    case explicitDegrees = "explicit_degrees"
    case hmsDMSLetters = "hms_dms_letters"
    case hmsDMSSymbols = "hms_dms_symbols"
    case colonSeparated = "colon_separated"
    case simbad = "simbad"
    case slashSeparated = "slash_separated"
    case decimalHours = "decimal_hours"
    case decimalMinutes = "decimal_minutes"
    case mixedSexagesimalDecimal = "mixed_sexagesimal_decimal"
    case namedFields = "named_fields"
    case json = "json"
    case csvEscapedJSON = "csv_escaped_json"
    case fitsWCS = "fits_wcs"
    case fitsAmateur = "fits_amateur"
    case freeText = "free_text"
}

/// Options controlling deterministic coordinate parsing and frame defaults.
public struct ParseOptions: Sendable, Hashable {
    public var defaultFrame: ReferenceFrame
    public var unlabeledDecimalRAPolicy: UnlabeledDecimalRAPolicy
    public var rangePolicy: RangePolicy
    public var wrapExactUpperBound: Bool
    public var allowDecimalComma: Bool
    public var allowAmateurFITSKeywords: Bool
    public var maxInputBytes: Int

    public init(
        defaultFrame: ReferenceFrame = .fk5J2000,
        unlabeledDecimalRAPolicy: UnlabeledDecimalRAPolicy = .ambiguous,
        rangePolicy: RangePolicy = .strict,
        wrapExactUpperBound: Bool = true,
        allowDecimalComma: Bool = true,
        allowAmateurFITSKeywords: Bool = true,
        maxInputBytes: Int = 131_072
    ) {
        self.defaultFrame = defaultFrame
        self.unlabeledDecimalRAPolicy = unlabeledDecimalRAPolicy
        self.rangePolicy = rangePolicy
        self.wrapExactUpperBound = wrapExactUpperBound
        self.allowDecimalComma = allowDecimalComma
        self.allowAmateurFITSKeywords = allowAmateurFITSKeywords
        self.maxInputBytes = maxInputBytes
    }
}

/// Character span within the original input string.
public struct SourceSpan: Sendable, Hashable, Codable {
    public let startOffset: Int
    public let endOffset: Int
    public let matchedText: String

    public init(startOffset: Int, endOffset: Int, matchedText: String) {
        self.startOffset = startOffset
        self.endOffset = endOffset
        self.matchedText = matchedText
    }
}

/// Diagnostic evidence describing how reference frame / equinox was determined.
public enum FrameEvidence: String, Sendable, Hashable, Codable {
    case explicitInlineTag = "explicit_inline_tag"
    case explicitFITSMetadata = "explicit_fits_metadata"
    case explicitJSONField = "explicit_json_field"
    case assumedDefault = "assumed_default"
}

/// A valid candidate coordinate interpretation produced by the parser.
public struct ParseCandidate: Sendable, Hashable, Codable {
    public let coordinate: EquatorialCoordinate
    public let format: CoordinateFormat
    public let raUnit: RAUnit
    public let raSourceUnitAssumed: Bool
    public let frameEvidence: FrameEvidence
    public let warnings: [String]
    public let assumptions: [String]
    public let sourceSpans: [SourceSpan]
    public let label: String

    public init(
        coordinate: EquatorialCoordinate,
        format: CoordinateFormat,
        raUnit: RAUnit,
        raSourceUnitAssumed: Bool,
        frameEvidence: FrameEvidence,
        warnings: [String] = [],
        assumptions: [String] = [],
        sourceSpans: [SourceSpan] = [],
        label: String
    ) {
        self.coordinate = coordinate
        self.format = format
        self.raUnit = raUnit
        self.raSourceUnitAssumed = raSourceUnitAssumed
        self.frameEvidence = frameEvidence
        self.warnings = warnings
        self.assumptions = assumptions
        self.sourceSpans = sourceSpans
        self.label = label
    }
}

/// Reason why an input produced multiple candidates requiring disambiguation.
public enum AmbiguityReason: String, Sendable, Hashable, Codable {
    case unlabeledDecimalRA
    case multipleCoordinatePairs
    case alternateFITSWorldCoordinateSystems
    case conflictingFormats
}

/// Top-level result returned by `CoordinateParser.parse`.
public enum ParseOutcome: Sendable, Hashable {
    case resolved(ParseCandidate)
    case ambiguous(reason: AmbiguityReason, candidates: [ParseCandidate], diagnostics: [String])
}

/// Structured, typed errors for coordinate parsing, validation, and frame conversion.
public enum CoordinateError: Error, Sendable, Hashable, LocalizedError {
    case emptyInput
    case inputTooLarge(bytes: Int, limit: Int)
    case nonFiniteValue
    case invalidSyntax(String)
    case missingCoordinateComponent(String)
    case rightAscensionOutOfRange(Double)
    case declinationOutOfRange(Double)
    case sexagesimalComponentOutOfRange(String)
    case malformedJSON(String)
    case duplicateOrConflictingFields(String)
    case unsupportedCoordinateSystem(String)
    case unsupportedFrame(String)
    case missingMetadata(String)
    case unsupportedFrameTransformation(from: ReferenceFrame, to: ReferenceFrame)

    public var errorCode: String {
        switch self {
        case .emptyInput: return "empty_input"
        case .inputTooLarge: return "input_too_large"
        case .nonFiniteValue: return "non_finite_value"
        case .invalidSyntax: return "invalid_syntax"
        case .missingCoordinateComponent: return "missing_component"
        case .rightAscensionOutOfRange: return "ra_out_of_range"
        case .declinationOutOfRange: return "dec_out_of_range"
        case .sexagesimalComponentOutOfRange: return "sexagesimal_out_of_range"
        case .malformedJSON: return "malformed_json"
        case .duplicateOrConflictingFields: return "duplicate_or_conflicting_fields"
        case .unsupportedCoordinateSystem: return "unsupported_coordinate_system"
        case .unsupportedFrame: return "unsupported_frame"
        case .missingMetadata: return "missing_metadata"
        case .unsupportedFrameTransformation: return "unsupported_frame_transformation"
        }
    }

    public var errorDescription: String? {
        switch self {
        case .emptyInput:
            return "Input is empty."
        case let .inputTooLarge(bytes, limit):
            return "Input size (\(bytes) bytes) exceeds the maximum allowed limit (\(limit) bytes)."
        case .nonFiniteValue:
            return "Coordinate contains a non-finite value (NaN or Infinity)."
        case let .invalidSyntax(detail):
            return "Invalid coordinate syntax: \(detail)"
        case let .missingCoordinateComponent(detail):
            return "Incomplete coordinate pair: \(detail)"
        case let .rightAscensionOutOfRange(val):
            return "Right Ascension \(val)° is outside the valid range [0, 360)."
        case let .declinationOutOfRange(val):
            return "Declination \(val)° is outside the valid range [-90, +90]."
        case let .sexagesimalComponentOutOfRange(detail):
            return "Sexagesimal component out of range: \(detail)"
        case let .malformedJSON(detail):
            return "Malformed JSON coordinate payload: \(detail)"
        case let .duplicateOrConflictingFields(detail):
            return "Duplicate or conflicting coordinate fields: \(detail)"
        case let .unsupportedCoordinateSystem(detail):
            return "Unsupported coordinate system: \(detail)"
        case let .unsupportedFrame(detail):
            return "Unsupported reference frame: \(detail)"
        case let .missingMetadata(detail):
            return "Missing required metadata: \(detail)"
        case let .unsupportedFrameTransformation(from, to):
            return "Frame transformation from \(from.displayName) to \(to.displayName) is not supported yet."
        }
    }
}
