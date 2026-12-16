import Foundation

/// Canonical validated equatorial coordinate pair in Double precision.
///
/// - `raDegrees` is canonicalized in `[0, 360)`.
/// - `decDegrees` is canonicalized in `[-90, +90]`, with `-0.0` normalized to `+0.0`.
public struct EquatorialCoordinate: Sendable, Hashable, Codable {
    public let raDegrees: Double
    public let decDegrees: Double
    public let frame: ReferenceFrame
    public let frameIsAssumed: Bool

    /// Validates and constructs an equatorial coordinate.
    public init(
        raDegrees: Double,
        decDegrees: Double,
        frame: ReferenceFrame = .fk5J2000,
        frameIsAssumed: Bool = true,
        rangePolicy: RangePolicy = .strict,
        wrapExactUpperBound: Bool = true
    ) throws {
        guard raDegrees.isFinite, decDegrees.isFinite else {
            throw CoordinateError.nonFiniteValue
        }

        let canonicalRA: Double
        switch rangePolicy {
        case .strict:
            if raDegrees == 360.0 && wrapExactUpperBound {
                canonicalRA = 0.0
            } else if raDegrees >= 0.0 && raDegrees < 360.0 {
                canonicalRA = (raDegrees == 0.0) ? 0.0 : raDegrees
            } else {
                throw CoordinateError.rightAscensionOutOfRange(raDegrees)
            }
        case .normalizeWrap:
            var wrapped = raDegrees.truncatingRemainder(dividingBy: 360.0)
            if wrapped < 0.0 {
                wrapped += 360.0
            }
            if wrapped >= 360.0 || wrapped == 0.0 {
                wrapped = 0.0
            }
            canonicalRA = wrapped
        }

        guard decDegrees >= -90.0 && decDegrees <= 90.0 else {
            throw CoordinateError.declinationOutOfRange(decDegrees)
        }

        self.raDegrees = canonicalRA
        self.decDegrees = (decDegrees == 0.0) ? 0.0 : decDegrees
        self.frame = frame
        self.frameIsAssumed = frameIsAssumed
    }

    init(
        uncheckedRADegrees: Double,
        decDegrees: Double,
        frame: ReferenceFrame,
        frameIsAssumed: Bool
    ) {
        self.raDegrees = (uncheckedRADegrees == 0.0) ? 0.0 : uncheckedRADegrees
        self.decDegrees = (decDegrees == 0.0) ? 0.0 : decDegrees
        self.frame = frame
        self.frameIsAssumed = frameIsAssumed
    }

    /// Right ascension in hours `[0, 24)`.
    public var raHours: Double {
        raDegrees / 15.0
    }

    /// Unit direction vector in the coordinate's frame.
    public var unitVector: UnitVector3D {
        UnitVector3D(coordinate: self)
    }

    /// Locale-independent decimal degree pair, e.g., `350.201250000, +61.201666667`.
    public func formattedDecimalDegrees(fractionDigits: Int = 8) -> String {
        let raStr = Self.formatFixed(raDegrees, fractionDigits: fractionDigits)
        let decSign = decDegrees < 0 ? "-" : "+"
        let decStr = Self.formatFixed(abs(decDegrees), fractionDigits: fractionDigits)
        return "\(raStr), \(decSign)\(decStr)"
    }

    /// Locale-independent canonical RA decimal string.
    public func formattedRADecimalDegrees(fractionDigits: Int = 8) -> String {
        Self.formatFixed(raDegrees, fractionDigits: fractionDigits)
    }

    /// Locale-independent canonical Dec decimal string (always signed).
    public func formattedDecDecimalDegrees(fractionDigits: Int = 8) -> String {
        let sign = decDegrees < 0 ? "-" : "+"
        return "\(sign)\(Self.formatFixed(abs(decDegrees), fractionDigits: fractionDigits))"
    }

    /// Formats RA as sexagesimal HMS with exact rounding carry (never emits `60s` or `24h`).
    public func formattedHMS(fractionDigits: Int = 2, useSymbols: Bool = false) -> String {
        let clampedDigits = max(0, min(6, fractionDigits))
        let scale = pow(10.0, Double(clampedDigits))
        let totalSeconds = raHours * 3600.0
        var roundedScaled = (totalSeconds * scale).rounded()
        let maxScaled = 86400.0 * scale
        if roundedScaled >= maxScaled {
            roundedScaled = roundedScaled.truncatingRemainder(dividingBy: maxScaled)
        }
        let intTotal = Int64(roundedScaled)
        let factor = Int64(scale)
        let frac = intTotal % factor
        var wholeSeconds = intTotal / factor
        let hours = Int(wholeSeconds / 3600)
        wholeSeconds %= 3600
        let minutes = Int(wholeSeconds / 60)
        let seconds = Int(wholeSeconds % 60)

        let secStr = Self.formatPaddedSeconds(seconds: seconds, fraction: frac, digits: clampedDigits)
        if useSymbols {
            return String(format: "%02dh %02dm %@s", locale: Self.posixLocale, hours, minutes, secStr)
        }
        return String(format: "%02dh%02dm%@s", locale: Self.posixLocale, hours, minutes, secStr)
    }

    /// Formats Dec as sexagesimal DMS with exact rounding carry (never emits `60″` or `>90°`).
    public func formattedDMS(fractionDigits: Int = 2, useUnicodeSymbols: Bool = true) -> String {
        let clampedDigits = max(0, min(6, fractionDigits))
        let scale = pow(10.0, Double(clampedDigits))
        let isNegative = decDegrees < 0
        let totalArcseconds = abs(decDegrees) * 3600.0
        var roundedScaled = (totalArcseconds * scale).rounded()
        let maxScaled = 90.0 * 3600.0 * scale
        if roundedScaled > maxScaled {
            roundedScaled = maxScaled
        }
        let intTotal = Int64(roundedScaled)
        let factor = Int64(scale)
        let frac = intTotal % factor
        var wholeArcseconds = intTotal / factor
        let degrees = Int(wholeArcseconds / 3600)
        wholeArcseconds %= 3600
        let arcminutes = Int(wholeArcseconds / 60)
        let arcseconds = Int(wholeArcseconds % 60)

        let sign = (isNegative && intTotal > 0) ? "-" : "+"
        let secStr = Self.formatPaddedSeconds(seconds: arcseconds, fraction: frac, digits: clampedDigits)
        if useUnicodeSymbols {
            return String(
                format: "%@%02d°%02d′%@″",
                locale: Self.posixLocale,
                sign,
                degrees,
                arcminutes,
                secStr
            )
        }
        return String(
            format: "%@%02dd%02dm%@s",
            locale: Self.posixLocale,
            sign,
            degrees,
            arcminutes,
            secStr
        )
    }

    /// Formats canonical human-readable HMS / DMS pair.
    public func formattedSexagesimalPair(
        raFractionDigits: Int = 2,
        decFractionDigits: Int = 2
    ) -> String {
        "\(formattedHMS(fractionDigits: raFractionDigits)) \(formattedDMS(fractionDigits: decFractionDigits))"
    }

    private static let posixLocale = Locale(identifier: "en_US_POSIX")

    private static func formatFixed(_ value: Double, fractionDigits: Int) -> String {
        let clamped = max(0, min(12, fractionDigits))
        let clean = (value == 0.0) ? 0.0 : value
        let raw = String(format: "%.\(clamped)f", locale: posixLocale, clean)
        if clamped == 0 {
            return raw
        }
        // Trim redundant trailing zeros while preserving at least one digit after the dot if fractional.
        var s = raw
        while s.last == "0" {
            s.removeLast()
        }
        if s.last == "." {
            s.removeLast()
        }
        return s
    }

    private static func formatPaddedSeconds(seconds: Int, fraction: Int64, digits: Int) -> String {
        let whole = String(format: "%02d", locale: posixLocale, seconds)
        guard digits > 0 else {
            return whole
        }
        let fracStr = String(format: "%0\(digits)lld", locale: posixLocale, fraction)
        return "\(whole).\(fracStr)"
    }
}
