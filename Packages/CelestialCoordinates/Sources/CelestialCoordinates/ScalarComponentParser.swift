import Foundation

/// Parsed single RA or Dec scalar component prior to pair assembly.
struct ParsedScalarComponent: Sendable {
    enum Style: Sendable {
        case plainDecimal
        case explicitDegreesDecimal
        case explicitHoursDecimal
        case sexagesimalHMSLetters
        case sexagesimalHMSSymbols
        case sexagesimalDMSLetters
        case sexagesimalDMSSymbols
        case decimalMinutesHours
        case decimalMinutesDegrees
        case colonSexagesimal
        case spaceSexagesimal
    }

    let valueInDegrees: Double
    let unit: RAUnit
    let unitIsExplicit: Bool
    let isSigned: Bool
    let hasExplicitNegativeSign: Bool
    let style: Style
}

/// Deterministic parser for individual Right Ascension and Declination scalar components.
enum ScalarComponentParser {
    static func normalizeSymbols(in input: String, preserveProseApostrophes: Bool) -> String {
        var out = String()
        out.reserveCapacity(input.count)
        let scalars = Array(input.unicodeScalars)
        for i in scalars.indices {
            let s = scalars[i]
            switch s {
            case "\u{00A0}", "\u{2007}", "\u{202F}", "\u{2009}":
                out.append(" ")
            case "\u{2212}", "\u{2013}", "\u{2014}": // minus, en-dash, em-dash
                out.append("-")
            case "\u{25E6}", "\u{00BA}": // white bullet ◦, masculine ordinal º
                out.append("°")
            case "\u{2032}": // prime ′
                out.append("'")
            case "\u{2033}": // double prime ″
                out.append("\"")
            case "\u{2018}", "\u{2019}": // ‘ ’
                if preserveProseApostrophes {
                    let prevIsDigit = i > 0 && CharacterSet.decimalDigits.contains(scalars[i - 1])
                    let nextIsSpaceOrDigitOrEnd = (i + 1 == scalars.count)
                        || CharacterSet.decimalDigits.contains(scalars[i + 1])
                        || CharacterSet.whitespacesAndNewlines.contains(scalars[i + 1])
                        || scalars[i + 1] == "," || scalars[i + 1] == ";" || scalars[i + 1] == "/"
                    if prevIsDigit && nextIsSpaceOrDigitOrEnd {
                        out.append("'")
                    } else {
                        out.unicodeScalars.append(s)
                    }
                } else {
                    out.append("'")
                }
            case "\u{201C}", "\u{201D}": // “ ”
                if preserveProseApostrophes {
                    let prevIsDigit = i > 0 && CharacterSet.decimalDigits.contains(scalars[i - 1])
                    if prevIsDigit {
                        out.append("\"")
                    } else {
                        out.unicodeScalars.append(s)
                    }
                } else {
                    out.append("\"")
                }
            default:
                out.unicodeScalars.append(s)
            }
        }
        return out
    }

    static func parseRightAscension(
        _ raw: String,
        allowDecimalComma: Bool,
        rangePolicy: RangePolicy,
        wrapExactUpperBound: Bool
    ) throws -> ParsedScalarComponent {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw CoordinateError.missingCoordinateComponent("Right Ascension is empty.")
        }
        try rejectNonFiniteTokens(in: trimmed)

        // Check if explicit sexagesimal or unit-tagged
        if let parsed = try parseUnitTaggedOrSexagesimalRA(
            trimmed,
            allowDecimalComma: allowDecimalComma
        ) {
            try validateRA(
                degrees: parsed.valueInDegrees,
                rangePolicy: rangePolicy,
                wrapExactUpperBound: wrapExactUpperBound
            )
            return parsed
        }

        // Plain decimal number
        if let num = parseDecimalNumber(trimmed, allowDecimalComma: allowDecimalComma) {
            if num < 0 && rangePolicy == .strict {
                throw CoordinateError.rightAscensionOutOfRange(num)
            }
            try validateRA(
                degrees: num,
                rangePolicy: rangePolicy,
                wrapExactUpperBound: wrapExactUpperBound
            )
            return ParsedScalarComponent(
                valueInDegrees: num,
                unit: .degrees,
                unitIsExplicit: false,
                isSigned: trimmed.hasPrefix("+") || trimmed.hasPrefix("-"),
                hasExplicitNegativeSign: trimmed.hasPrefix("-"),
                style: .plainDecimal
            )
        }

        throw CoordinateError.invalidSyntax("Unrecognized Right Ascension '\(trimmed)'.")
    }

    static func parseDeclination(
        _ raw: String,
        allowDecimalComma: Bool
    ) throws -> ParsedScalarComponent {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw CoordinateError.missingCoordinateComponent("Declination is empty.")
        }
        try rejectNonFiniteTokens(in: trimmed)

        if let parsed = try parseUnitTaggedOrSexagesimalDec(
            trimmed,
            allowDecimalComma: allowDecimalComma
        ) {
            guard parsed.valueInDegrees >= -90.0 && parsed.valueInDegrees <= 90.0 else {
                throw CoordinateError.declinationOutOfRange(parsed.valueInDegrees)
            }
            return parsed
        }

        if let num = parseDecimalNumber(trimmed, allowDecimalComma: allowDecimalComma) {
            guard num >= -90.0 && num <= 90.0 else {
                throw CoordinateError.declinationOutOfRange(num)
            }
            return ParsedScalarComponent(
                valueInDegrees: (num == 0.0) ? 0.0 : num,
                unit: .degrees,
                unitIsExplicit: false,
                isSigned: trimmed.hasPrefix("+") || trimmed.hasPrefix("-"),
                hasExplicitNegativeSign: trimmed.hasPrefix("-"),
                style: .plainDecimal
            )
        }

        throw CoordinateError.invalidSyntax("Unrecognized Declination '\(trimmed)'.")
    }

    static func validateRA(
        degrees: Double,
        rangePolicy: RangePolicy,
        wrapExactUpperBound: Bool
    ) throws {
        guard degrees.isFinite else {
            throw CoordinateError.nonFiniteValue
        }
        if rangePolicy == .strict {
            if degrees == 360.0 && wrapExactUpperBound {
                return
            }
            if degrees < 0.0 || degrees >= 360.0 {
                throw CoordinateError.rightAscensionOutOfRange(degrees)
            }
        }
    }

    static func rejectNonFiniteTokens(in text: String) throws {
        let lower = text.lowercased()
        let tokens = lower.split { !$0.isLetter && $0 != "." }
        for tok in tokens {
            if tok == "nan" || tok == "inf" || tok == "infinity" {
                throw CoordinateError.nonFiniteValue
            }
        }
    }

    static func parseDecimalNumber(_ raw: String, allowDecimalComma: Bool) -> Double? {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return nil }
        if s.contains(",") {
            guard allowDecimalComma else { return nil }
            // Must contain at most one comma and no period.
            let commaCount = s.filter { $0 == "," }.count
            guard commaCount == 1 && !s.contains(".") else { return nil }
            s = s.replacingOccurrences(of: ",", with: ".")
        }
        // Reject hex floats or internal spaces
        guard !s.contains(" "), !s.lowercased().contains("0x") else { return nil }
        // Support FITS D exponent
        let upper = s.uppercased()
        if upper.contains("D") {
            s = s.replacingOccurrences(of: "D", with: "E").replacingOccurrences(of: "d", with: "e")
        }
        guard let val = Double(s) else { return nil }
        guard val.isFinite else { return nil }
        return val
    }

    // MARK: - Private RA Sexagesimal / Unit-Tagged

    private static func parseUnitTaggedOrSexagesimalRA(
        _ s: String,
        allowDecimalComma: Bool
    ) throws -> ParsedScalarComponent? {
        // Check explicit degree decimal: e.g. "350.20125°" or "+350.20125d"
        if let degMatch = matchSuffixNumber(s, suffixes: ["°", "deg", "degs", "degree", "degrees", "d"], allowDecimalComma: allowDecimalComma) {
            return ParsedScalarComponent(
                valueInDegrees: degMatch.value,
                unit: .degrees,
                unitIsExplicit: true,
                isSigned: degMatch.isSigned,
                hasExplicitNegativeSign: degMatch.isNegative,
                style: .explicitDegreesDecimal
            )
        }

        // Check explicit decimal hours: e.g. "23.34675h" or "23.34675 hr"
        if let hrMatch = matchSuffixNumber(s, suffixes: ["hr", "hrs", "hour", "hours", "h"], allowDecimalComma: allowDecimalComma) {
            let deg = hrMatch.value * 15.0
            return ParsedScalarComponent(
                valueInDegrees: deg,
                unit: .hours,
                unitIsExplicit: true,
                isSigned: hrMatch.isSigned,
                hasExplicitNegativeSign: hrMatch.isNegative,
                style: .explicitHoursDecimal
            )
        }

        // Colon-separated: HH:MM[:SS.ss]
        if s.contains(":") && !containsAnyUnitLetterOrSymbol(s) {
            let comps = try parseColonComponents(s, allowDecimalComma: allowDecimalComma)
            if comps.isNegative {
                throw CoordinateError.rightAscensionOutOfRange(-comps.magnitude)
            }
            if comps.primary >= 24.0 {
                if comps.primary == 24.0 && comps.minutes == 0.0 && comps.seconds == 0.0 {
                    // 24:00:00 handled as 360 -> 0 by range validation
                } else {
                    throw CoordinateError.rightAscensionOutOfRange(comps.magnitude * 15.0)
                }
            }
            return ParsedScalarComponent(
                valueInDegrees: comps.magnitude * 15.0,
                unit: .hours,
                unitIsExplicit: false,
                isSigned: comps.isSigned,
                hasExplicitNegativeSign: false,
                style: .colonSexagesimal
            )
        }

        // Explicit HMS markers (h / m / s) or DMS degree markers (° / ' / ") on RA
        if let hms = try parseExplicitHMS(s, allowDecimalComma: allowDecimalComma) {
            if hms.isNegative {
                throw CoordinateError.rightAscensionOutOfRange(-hms.totalHours * 15.0)
            }
            if hms.hours > 24 || (hms.hours == 24 && (hms.minutes != 0 || hms.seconds != 0)) {
                throw CoordinateError.rightAscensionOutOfRange(hms.totalHours * 15.0)
            }
            return ParsedScalarComponent(
                valueInDegrees: hms.totalHours * 15.0,
                unit: .hours,
                unitIsExplicit: true,
                isSigned: hms.isSigned,
                hasExplicitNegativeSign: false,
                style: hms.isDecimalMinutes ? .decimalMinutesHours : .sexagesimalHMSLetters
            )
        }

        // Explicit degree sexagesimal RA (e.g. 23°20′48.3″) — MUST stay degrees, never hours!
        if s.contains("°") || s.contains("'") || s.contains("\"") {
            if let dms = try parseExplicitDMS(s, allowDecimalComma: allowDecimalComma) {
                if dms.isNegative {
                    throw CoordinateError.rightAscensionOutOfRange(-dms.magnitude)
                }
                return ParsedScalarComponent(
                    valueInDegrees: dms.magnitude,
                    unit: .degrees,
                    unitIsExplicit: true,
                    isSigned: dms.isSigned,
                    hasExplicitNegativeSign: false,
                    style: dms.isDecimalMinutes ? .decimalMinutesDegrees : .sexagesimalDMSSymbols
                )
            }
        }

        // Space-separated SIMBAD sexagesimal: "23 20 48.3" or "23 20.805" or "23 20"
        if let spaceComps = try parseSpaceComponents(s, allowDecimalComma: allowDecimalComma) {
            if spaceComps.isNegative {
                throw CoordinateError.rightAscensionOutOfRange(-spaceComps.magnitude * 15.0)
            }
            if spaceComps.primary > 24.0 || (spaceComps.primary == 24.0 && (spaceComps.minutes != 0 || spaceComps.seconds != 0)) {
                throw CoordinateError.rightAscensionOutOfRange(spaceComps.magnitude * 15.0)
            }
            return ParsedScalarComponent(
                valueInDegrees: spaceComps.magnitude * 15.0,
                unit: .hours,
                unitIsExplicit: false,
                isSigned: spaceComps.isSigned,
                hasExplicitNegativeSign: false,
                style: .spaceSexagesimal
            )
        }

        return nil
    }

    // MARK: - Private Dec Sexagesimal / Unit-Tagged

    private static func parseUnitTaggedOrSexagesimalDec(
        _ s: String,
        allowDecimalComma: Bool
    ) throws -> ParsedScalarComponent? {
        // Explicit decimal degrees with ° / deg / d
        if let degMatch = matchSuffixNumber(s, suffixes: ["°", "deg", "degs", "degree", "degrees", "d"], allowDecimalComma: allowDecimalComma) {
            return ParsedScalarComponent(
                valueInDegrees: (degMatch.value == 0.0) ? 0.0 : degMatch.value,
                unit: .degrees,
                unitIsExplicit: true,
                isSigned: degMatch.isSigned,
                hasExplicitNegativeSign: degMatch.isNegative,
                style: .explicitDegreesDecimal
            )
        }

        // Colon-separated: [+/-]DD:MM[:SS.ss]
        if s.contains(":") && !containsAnyUnitLetterOrSymbol(s) {
            let comps = try parseColonComponents(s, allowDecimalComma: allowDecimalComma)
            let signedVal = comps.isNegative ? -comps.magnitude : comps.magnitude
            return ParsedScalarComponent(
                valueInDegrees: (signedVal == 0.0) ? 0.0 : signedVal,
                unit: .degrees,
                unitIsExplicit: false,
                isSigned: comps.isSigned,
                hasExplicitNegativeSign: comps.isNegative,
                style: .colonSexagesimal
            )
        }

        // Explicit DMS with symbols (° ' ") or letters (d m s)
        if let dms = try parseExplicitDMS(s, allowDecimalComma: allowDecimalComma) {
            let signedVal = dms.isNegative ? -dms.magnitude : dms.magnitude
            let style: ParsedScalarComponent.Style
            if dms.isDecimalMinutes {
                style = .decimalMinutesDegrees
            } else if dms.usedLetters {
                style = .sexagesimalDMSLetters
            } else {
                style = .sexagesimalDMSSymbols
            }
            return ParsedScalarComponent(
                valueInDegrees: (signedVal == 0.0) ? 0.0 : signedVal,
                unit: .degrees,
                unitIsExplicit: true,
                isSigned: dms.isSigned,
                hasExplicitNegativeSign: dms.isNegative,
                style: style
            )
        }

        // Space-separated SIMBAD sexagesimal: "[+/-]61 12 06"
        if let spaceComps = try parseSpaceComponents(s, allowDecimalComma: allowDecimalComma) {
            let signedVal = spaceComps.isNegative ? -spaceComps.magnitude : spaceComps.magnitude
            return ParsedScalarComponent(
                valueInDegrees: (signedVal == 0.0) ? 0.0 : signedVal,
                unit: .degrees,
                unitIsExplicit: false,
                isSigned: spaceComps.isSigned,
                hasExplicitNegativeSign: spaceComps.isNegative,
                style: .spaceSexagesimal
            )
        }

        return nil
    }

    // MARK: - Low-Level Component Tokenizers

    private struct SuffixNumber {
        let value: Double
        let isSigned: Bool
        let isNegative: Bool
    }

    private static func matchSuffixNumber(
        _ s: String,
        suffixes: [String],
        allowDecimalComma: Bool
    ) -> SuffixNumber? {
        let trimmed = s.trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = trimmed.lowercased()
        for suffix in suffixes {
            if lower.hasSuffix(suffix) {
                let prefixEnd = trimmed.index(trimmed.endIndex, offsetBy: -suffix.count)
                let numberPart = String(trimmed[..<prefixEnd]).trimmingCharacters(in: .whitespacesAndNewlines)
                if let val = parseDecimalNumber(numberPart, allowDecimalComma: allowDecimalComma) {
                    return SuffixNumber(
                        value: val,
                        isSigned: numberPart.hasPrefix("+") || numberPart.hasPrefix("-"),
                        isNegative: numberPart.hasPrefix("-")
                    )
                }
            }
        }
        return nil
    }

    private struct SexagesimalTuple {
        let isSigned: Bool
        let isNegative: Bool
        let primary: Double
        let minutes: Double
        let seconds: Double
        var magnitude: Double { primary + minutes / 60.0 + seconds / 3600.0 }
    }

    private static func parseColonComponents(
        _ s: String,
        allowDecimalComma: Bool
    ) throws -> SexagesimalTuple {
        let (isSigned, isNegative, unsigned) = extractLeadingSign(s)
        let parts = unsigned.split(separator: ":", omittingEmptySubsequences: false).map {
            String($0).trimmingCharacters(in: .whitespaces)
        }
        guard parts.count == 2 || parts.count == 3 else {
            throw CoordinateError.invalidSyntax("Expected 2 or 3 colon-separated fields in '\(s)'.")
        }
        return try validateSexagesimalParts(
            parts,
            isSigned: isSigned,
            isNegative: isNegative,
            allowDecimalComma: allowDecimalComma,
            original: s
        )
    }

    private static func parseSpaceComponents(
        _ s: String,
        allowDecimalComma: Bool
    ) throws -> SexagesimalTuple? {
        let (isSigned, isNegative, unsigned) = extractLeadingSign(s)
        let parts = unsigned.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        guard parts.count == 2 || parts.count == 3 else {
            return nil
        }
        // Reject if any part has letters (other than scientific e/d if malformed)
        for p in parts {
            guard p.allSatisfy({ $0.isNumber || $0 == "." || $0 == "," }) else {
                return nil
            }
        }
        return try validateSexagesimalParts(
            parts,
            isSigned: isSigned,
            isNegative: isNegative,
            allowDecimalComma: allowDecimalComma,
            original: s
        )
    }

    private static func validateSexagesimalParts(
        _ parts: [String],
        isSigned: Bool,
        isNegative: Bool,
        allowDecimalComma: Bool,
        original: String
    ) throws -> SexagesimalTuple {
        guard let p0 = parseUnsignedIntegerOrDecimal(parts[0], allowDecimalComma: allowDecimalComma) else {
            throw CoordinateError.invalidSyntax("Invalid leading component in '\(original)'.")
        }
        guard let p1 = parseUnsignedIntegerOrDecimal(parts[1], allowDecimalComma: allowDecimalComma) else {
            throw CoordinateError.invalidSyntax("Invalid minutes component in '\(original)'.")
        }
        let p2: Double
        if parts.count == 3 {
            // Primary and minutes must be integers when seconds are present.
            guard p0.isInteger && p1.isInteger else {
                throw CoordinateError.invalidSyntax("Fractional hours/degrees/minutes cannot be followed by seconds in '\(original)'.")
            }
            guard let secParsed = parseUnsignedIntegerOrDecimal(parts[2], allowDecimalComma: allowDecimalComma) else {
                throw CoordinateError.invalidSyntax("Invalid seconds component in '\(original)'.")
            }
            p2 = secParsed.value
        } else {
            guard p0.isInteger else {
                throw CoordinateError.invalidSyntax("Fractional hours/degrees cannot be followed by minutes in '\(original)'.")
            }
            p2 = 0.0
        }

        guard p1.value >= 0.0 && p1.value < 60.0 else {
            throw CoordinateError.sexagesimalComponentOutOfRange("Minutes \(p1.value) must be in [0, 60).")
        }
        guard p2 >= 0.0 && p2 < 60.0 else {
            throw CoordinateError.sexagesimalComponentOutOfRange("Seconds \(p2) must be in [0, 60).")
        }
        return SexagesimalTuple(
            isSigned: isSigned,
            isNegative: isNegative,
            primary: p0.value,
            minutes: p1.value,
            seconds: p2
        )
    }

    private struct HMSResult {
        let isSigned: Bool
        let isNegative: Bool
        let hours: Double
        let minutes: Double
        let seconds: Double
        let isDecimalMinutes: Bool
        var totalHours: Double { hours + minutes / 60.0 + seconds / 3600.0 }
    }

    private static func parseExplicitHMS(
        _ s: String,
        allowDecimalComma: Bool
    ) throws -> HMSResult? {
        let lower = s.lowercased()
        guard lower.contains("h") else { return nil }
        guard !lower.contains("°"), !lower.contains("'"), !lower.contains("\""), !lower.contains("d") else {
            return nil
        }

        let (isSigned, isNegative, unsigned) = extractLeadingSign(s)
        let tokens = try tokenizeNumberUnitPairs(unsigned, allowedUnits: ["h", "m", "s"], allowDecimalComma: allowDecimalComma)
        guard !tokens.isEmpty else { return nil }

        var h: (Double, Bool)?
        var m: (Double, Bool)?
        var sec: (Double, Bool)?
        for (val, isInt, unit) in tokens {
            switch unit {
            case "h":
                if h != nil || m != nil || sec != nil { throw CoordinateError.invalidSyntax("Out-of-order or duplicate 'h' in '\(s)'.") }
                h = (val, isInt)
            case "m":
                if m != nil || sec != nil { throw CoordinateError.invalidSyntax("Out-of-order or duplicate 'm' in '\(s)'.") }
                m = (val, isInt)
            case "s":
                if sec != nil { throw CoordinateError.invalidSyntax("Duplicate 's' in '\(s)'.") }
                sec = (val, isInt)
            default:
                return nil
            }
        }
        guard let hVal = h else { return nil }
        if (m != nil || sec != nil) && !hVal.1 {
            throw CoordinateError.invalidSyntax("Fractional hours cannot be combined with minutes/seconds in '\(s)'.")
        }
        if let mVal = m, sec != nil && !mVal.1 {
            throw CoordinateError.invalidSyntax("Fractional minutes cannot be combined with seconds in '\(s)'.")
        }
        let minVal = m?.0 ?? 0.0
        let secVal = sec?.0 ?? 0.0
        guard minVal >= 0.0 && minVal < 60.0 else {
            throw CoordinateError.sexagesimalComponentOutOfRange("Minutes \(minVal) must be in [0, 60).")
        }
        guard secVal >= 0.0 && secVal < 60.0 else {
            throw CoordinateError.sexagesimalComponentOutOfRange("Seconds \(secVal) must be in [0, 60).")
        }
        let isDecMin = (m != nil && sec == nil && !(m?.1 ?? true))
        return HMSResult(
            isSigned: isSigned,
            isNegative: isNegative,
            hours: hVal.0,
            minutes: minVal,
            seconds: secVal,
            isDecimalMinutes: isDecMin
        )
    }

    private struct DMSResult {
        let isSigned: Bool
        let isNegative: Bool
        let degrees: Double
        let minutes: Double
        let seconds: Double
        let usedLetters: Bool
        let isDecimalMinutes: Bool
        var magnitude: Double { degrees + minutes / 60.0 + seconds / 3600.0 }
    }

    private static func parseExplicitDMS(
        _ s: String,
        allowDecimalComma: Bool
    ) throws -> DMSResult? {
        let lower = s.lowercased()
        let hasSymbol = lower.contains("°") || lower.contains("'") || lower.contains("\"")
        let hasLetter = lower.contains("d") || lower.contains("m") || lower.contains("s")
        guard hasSymbol || hasLetter else { return nil }
        // Must have a degree marker (`°` or `d`)
        guard lower.contains("°") || lower.contains("d") else { return nil }
        guard !lower.contains("h") else { return nil }

        let (isSigned, isNegative, unsigned) = extractLeadingSign(s)
        let tokens = try tokenizeNumberUnitPairs(
            unsigned,
            allowedUnits: ["°", "d", "'", "m", "\"", "s"],
            allowDecimalComma: allowDecimalComma
        )
        guard !tokens.isEmpty else { return nil }

        var d: (Double, Bool)?
        var m: (Double, Bool)?
        var sec: (Double, Bool)?
        var usedLetters = false
        for (val, isInt, unit) in tokens {
            switch unit {
            case "°", "d":
                if unit == "d" { usedLetters = true }
                if d != nil || m != nil || sec != nil { throw CoordinateError.invalidSyntax("Out-of-order or duplicate degree unit in '\(s)'.") }
                d = (val, isInt)
            case "'", "m":
                if unit == "m" { usedLetters = true }
                if m != nil || sec != nil { throw CoordinateError.invalidSyntax("Out-of-order or duplicate arcminute unit in '\(s)'.") }
                m = (val, isInt)
            case "\"", "s":
                if unit == "s" { usedLetters = true }
                if sec != nil { throw CoordinateError.invalidSyntax("Duplicate arcsecond unit in '\(s)'.") }
                sec = (val, isInt)
            default:
                return nil
            }
        }
        guard let dVal = d else { return nil }
        if (m != nil || sec != nil) && !dVal.1 {
            throw CoordinateError.invalidSyntax("Fractional degrees cannot be combined with arcminutes/arcseconds in '\(s)'.")
        }
        if let mVal = m, sec != nil && !mVal.1 {
            throw CoordinateError.invalidSyntax("Fractional arcminutes cannot be combined with arcseconds in '\(s)'.")
        }
        let minVal = m?.0 ?? 0.0
        let secVal = sec?.0 ?? 0.0
        guard minVal >= 0.0 && minVal < 60.0 else {
            throw CoordinateError.sexagesimalComponentOutOfRange("Arcminutes \(minVal) must be in [0, 60).")
        }
        guard secVal >= 0.0 && secVal < 60.0 else {
            throw CoordinateError.sexagesimalComponentOutOfRange("Arcseconds \(secVal) must be in [0, 60).")
        }
        let isDecMin = (m != nil && sec == nil && !(m?.1 ?? true))
        return DMSResult(
            isSigned: isSigned,
            isNegative: isNegative,
            degrees: dVal.0,
            minutes: minVal,
            seconds: secVal,
            usedLetters: usedLetters,
            isDecimalMinutes: isDecMin
        )
    }

    private static func tokenizeNumberUnitPairs(
        _ input: String,
        allowedUnits: Set<String>,
        allowDecimalComma: Bool
    ) throws -> [(Double, Bool, String)] {
        var result: [(Double, Bool, String)] = []
        let chars = Array(input.lowercased())
        var idx = 0
        while idx < chars.count {
            while idx < chars.count && chars[idx].isWhitespace {
                idx += 1
            }
            if idx >= chars.count { break }

            let numStart = idx
            var sawDigit = false
            var sawSep = false
            while idx < chars.count {
                let c = chars[idx]
                if c.isNumber {
                    sawDigit = true
                    idx += 1
                } else if (c == "." || (allowDecimalComma && c == ",")) && !sawSep {
                    sawSep = true
                    idx += 1
                } else {
                    break
                }
            }
            guard sawDigit else {
                throw CoordinateError.invalidSyntax("Expected numeric component in '\(input)'.")
            }
            let numStr = String(chars[numStart..<idx])
            guard let parsedNum = parseUnsignedIntegerOrDecimal(numStr, allowDecimalComma: allowDecimalComma) else {
                throw CoordinateError.invalidSyntax("Malformed number '\(numStr)' in '\(input)'.")
            }

            while idx < chars.count && chars[idx].isWhitespace {
                idx += 1
            }
            guard idx < chars.count else {
                // Bare trailing number without unit (e.g. `23h 20m 48.3` is rejected unless unit is present)
                throw CoordinateError.invalidSyntax("Missing unit suffix after '\(numStr)' in '\(input)'.")
            }
            // Handle ASCII '' (two single quotes) as "
            if idx + 1 < chars.count && chars[idx] == "'" && chars[idx + 1] == "'" {
                guard allowedUnits.contains("\"") else {
                    throw CoordinateError.invalidSyntax("Unexpected arcsecond marker in '\(input)'.")
                }
                result.append((parsedNum.value, parsedNum.isInteger, "\""))
                idx += 2
                continue
            }

            let unitChar = String(chars[idx])
            guard allowedUnits.contains(unitChar) else {
                throw CoordinateError.invalidSyntax("Unexpected unit '\(unitChar)' in '\(input)'.")
            }
            result.append((parsedNum.value, parsedNum.isInteger, unitChar))
            idx += 1
        }
        return result
    }

    private static func parseUnsignedIntegerOrDecimal(
        _ raw: String,
        allowDecimalComma: Bool
    ) -> (value: Double, isInteger: Bool)? {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return nil }
        guard !s.hasPrefix("+") && !s.hasPrefix("-") else { return nil }
        if s.contains(",") {
            guard allowDecimalComma && !s.contains(".") && s.filter({ $0 == "," }).count == 1 else {
                return nil
            }
            s = s.replacingOccurrences(of: ",", with: ".")
        }
        guard s.allSatisfy({ $0.isNumber || $0 == "." }) else { return nil }
        guard s.filter({ $0 == "." }).count <= 1 else { return nil }
        guard !s.hasPrefix(".") && !s.hasSuffix(".") else { return nil }
        guard let v = Double(s), v.isFinite else { return nil }
        return (v, !s.contains("."))
    }

    private static func extractLeadingSign(_ s: String) -> (isSigned: Bool, isNegative: Bool, unsigned: String) {
        let trimmed = s.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("-") {
            return (true, true, String(trimmed.dropFirst()).trimmingCharacters(in: .whitespaces))
        }
        if trimmed.hasPrefix("+") {
            return (true, false, String(trimmed.dropFirst()).trimmingCharacters(in: .whitespaces))
        }
        return (false, false, trimmed)
    }

    private static func containsAnyUnitLetterOrSymbol(_ s: String) -> Bool {
        let lower = s.lowercased()
        return lower.contains("h") || lower.contains("d") || lower.contains("m") || lower.contains("s")
            || lower.contains("°") || lower.contains("'") || lower.contains("\"")
    }
}
