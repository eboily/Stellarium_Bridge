import Foundation

/// Parsers for structured coordinate representations: CSV-escaped JSON, JSON,
/// FITS WCS / amateur headers, and named-field pairs.
enum StructuredFormatParsers {

    // MARK: - CSV-Escaped JSON & Raw JSON

    static func parseJSONOrCSVJSON(
        _ trimmed: String,
        options: ParseOptions
    ) throws -> ParseOutcome? {
        if trimmed.hasPrefix("\"") && trimmed.hasSuffix("\"") && trimmed.count >= 2 {
            // Attempt RFC 4180 CSV unescaping if inner content looks like JSON
            if let unquoted = unescapeRFC4180CSVField(trimmed) {
                let innerTrimmed = unquoted.trimmingCharacters(in: .whitespacesAndNewlines)
                if innerTrimmed.hasPrefix("{") && innerTrimmed.hasSuffix("}") {
                    return try parseJSONObject(
                        innerTrimmed,
                        rawInput: trimmed,
                        format: .csvEscapedJSON,
                        options: options
                    )
                }
            }
        }

        if trimmed.hasPrefix("{") || trimmed.hasPrefix("[") {
            if trimmed.hasPrefix("[") {
                throw CoordinateError.malformedJSON("Expected a JSON object with coordinate fields, got an array.")
            }
            return try parseJSONObject(
                trimmed,
                rawInput: trimmed,
                format: .json,
                options: options
            )
        }
        return nil
    }

    private static func unescapeRFC4180CSVField(_ field: String) -> String? {
        guard field.hasPrefix("\"") && field.hasSuffix("\"") && field.count >= 2 else {
            return nil
        }
        let inner = field.dropFirst().dropLast()
        var result = String()
        result.reserveCapacity(inner.count)
        var idx = inner.startIndex
        while idx < inner.endIndex {
            let ch = inner[idx]
            if ch == "\"" {
                let next = inner.index(after: idx)
                if next < inner.endIndex && inner[next] == "\"" {
                    result.append("\"")
                    idx = inner.index(after: next)
                } else {
                    // Single unescaped quote inside CSV-quoted string is malformed CSV escaping
                    return nil
                }
            } else {
                result.append(ch)
                idx = inner.index(after: idx)
            }
        }
        return result
    }

    private enum JSONValue {
        case number(Double)
        case string(String)
        case bool(Bool)
        case null
        case other
    }

    private static func parseJSONObject(
        _ jsonText: String,
        rawInput: String,
        format: CoordinateFormat,
        options: ParseOptions
    ) throws -> ParseOutcome {
        let entries = try scanFlatJSONObject(jsonText)

        var raEntry: (key: String, value: JSONValue)?
        var decEntry: (key: String, value: JSONValue)?
        var frameEntry: String?
        var unitEntry: String?

        let raKeys: Set<String> = ["ra", "rightascension", "right_ascension", "ra_deg", "raj2000", "ra_j2000"]
        let decKeys: Set<String> = ["dec", "declination", "dec_deg", "dej2000", "dec_j2000"]
        let frameKeys: Set<String> = ["frame", "radesys", "system", "equinox"]
        let unitKeys: Set<String> = ["ra_unit", "raunit", "unit", "units"]

        var seenCanonicalKeys: Set<String> = []

        for (key, value) in entries {
            let lk = key.lowercased()
            if !seenCanonicalKeys.insert(lk).inserted {
                throw CoordinateError.duplicateOrConflictingFields("Duplicate JSON key '\(key)' (case-insensitive).")
            }
            if raKeys.contains(lk) {
                if raEntry != nil {
                    throw CoordinateError.duplicateOrConflictingFields("Conflicting Right Ascension fields in JSON.")
                }
                raEntry = (lk, value)
            } else if decKeys.contains(lk) {
                if decEntry != nil {
                    throw CoordinateError.duplicateOrConflictingFields("Conflicting Declination fields in JSON.")
                }
                decEntry = (lk, value)
            } else if frameKeys.contains(lk) {
                if case let .string(s) = value {
                    if frameEntry != nil && frameEntry?.lowercased() != s.lowercased() {
                        throw CoordinateError.duplicateOrConflictingFields("Conflicting frame/equinox fields in JSON.")
                    }
                    frameEntry = s
                } else if case let .number(n) = value {
                    frameEntry = String(n)
                }
            } else if unitKeys.contains(lk) {
                if case let .string(s) = value {
                    unitEntry = s.lowercased()
                }
            }
        }

        guard let ra = raEntry, let dec = decEntry else {
            throw CoordinateError.missingCoordinateComponent("JSON object must contain both RA and Dec fields.")
        }

        let explicitFrame: ReferenceFrame?
        if let f = frameEntry {
            guard let parsedFrame = ReferenceFrame.parseIdentifier(f) else {
                throw CoordinateError.unsupportedFrame(f)
            }
            explicitFrame = parsedFrame
        } else if ra.key.contains("j2000") || dec.key.contains("j2000") {
            explicitFrame = .fk5J2000
        } else {
            explicitFrame = nil
        }

        let resolvedFrame = explicitFrame ?? options.defaultFrame
        let frameIsAssumed = (explicitFrame == nil)
        let frameEvidence: FrameEvidence = (explicitFrame != nil) ? .explicitJSONField : .assumedDefault

        var warnings: [String] = []
        var assumptions: [String] = []
        if frameIsAssumed {
            assumptions.append("Assumed reference frame \(resolvedFrame.displayName) (not specified in JSON).")
        }

        let parsedDec: ParsedScalarComponent
        switch dec.value {
        case let .number(d):
            guard d >= -90.0 && d <= 90.0 else { throw CoordinateError.declinationOutOfRange(d) }
            parsedDec = ParsedScalarComponent(
                valueInDegrees: (d == 0.0) ? 0.0 : d,
                unit: .degrees,
                unitIsExplicit: true,
                isSigned: d < 0,
                hasExplicitNegativeSign: d < 0,
                style: .plainDecimal
            )
        case let .string(s):
            let norm = ScalarComponentParser.normalizeSymbols(in: s, preserveProseApostrophes: false)
            parsedDec = try ScalarComponentParser.parseDeclination(norm, allowDecimalComma: false)
        default:
            throw CoordinateError.malformedJSON("Declination field must be a finite number or coordinate string.")
        }

        switch ra.value {
        case let .number(r):
            if unitEntry == "hours" || unitEntry == "hour" || unitEntry == "h" {
                let deg = r * 15.0
                let coord = try EquatorialCoordinate(
                    raDegrees: deg,
                    decDegrees: parsedDec.valueInDegrees,
                    frame: resolvedFrame,
                    frameIsAssumed: frameIsAssumed,
                    rangePolicy: options.rangePolicy,
                    wrapExactUpperBound: options.wrapExactUpperBound
                )
                return .resolved(ParseCandidate(
                    coordinate: coord,
                    format: format,
                    raUnit: .hours,
                    raSourceUnitAssumed: false,
                    frameEvidence: frameEvidence,
                    warnings: warnings,
                    assumptions: assumptions,
                    sourceSpans: [SourceSpan(startOffset: 0, endOffset: rawInput.count, matchedText: rawInput)],
                    label: "JSON (RA in hours)"
                ))
            }
            // JSON numeric RA defaults to degrees by documented JSON policy; warn if < 24 and no explicit unit key.
            let unitAssumed = (unitEntry == nil && ra.key != "ra_deg")
            if unitAssumed {
                assumptions.append("JSON numeric RA interpreted as decimal degrees.")
                if r >= 0 && r < 24 {
                    warnings.append("Numeric JSON RA (\(r)) is < 24 and treated as degrees by JSON convention.")
                }
            }
            let coord = try EquatorialCoordinate(
                raDegrees: r,
                decDegrees: parsedDec.valueInDegrees,
                frame: resolvedFrame,
                frameIsAssumed: frameIsAssumed,
                rangePolicy: options.rangePolicy,
                wrapExactUpperBound: options.wrapExactUpperBound
            )
            return .resolved(ParseCandidate(
                coordinate: coord,
                format: format,
                raUnit: .degrees,
                raSourceUnitAssumed: unitAssumed,
                frameEvidence: frameEvidence,
                warnings: warnings,
                assumptions: assumptions,
                sourceSpans: [SourceSpan(startOffset: 0, endOffset: rawInput.count, matchedText: rawInput)],
                label: "JSON (degrees)"
            ))

        case let .string(s):
            let norm = ScalarComponentParser.normalizeSymbols(in: s, preserveProseApostrophes: false)
            let parsedRA = try ScalarComponentParser.parseRightAscension(
                norm,
                allowDecimalComma: false,
                rangePolicy: options.rangePolicy,
                wrapExactUpperBound: options.wrapExactUpperBound
            )
            let coord = try EquatorialCoordinate(
                raDegrees: parsedRA.valueInDegrees,
                decDegrees: parsedDec.valueInDegrees,
                frame: resolvedFrame,
                frameIsAssumed: frameIsAssumed,
                rangePolicy: options.rangePolicy,
                wrapExactUpperBound: options.wrapExactUpperBound
            )
            return .resolved(ParseCandidate(
                coordinate: coord,
                format: format,
                raUnit: parsedRA.unit,
                raSourceUnitAssumed: !parsedRA.unitIsExplicit && parsedRA.style == .plainDecimal,
                frameEvidence: frameEvidence,
                warnings: warnings,
                assumptions: assumptions,
                sourceSpans: [SourceSpan(startOffset: 0, endOffset: rawInput.count, matchedText: rawInput)],
                label: "JSON (string coordinates)"
            ))

        default:
            throw CoordinateError.malformedJSON("Right Ascension field must be a finite number or coordinate string.")
        }
    }

    /// Minimal strict RFC 8259 JSON object scanner that catches duplicate keys and non-finite tokens.
    private static func scanFlatJSONObject(_ text: String) throws -> [(String, JSONValue)] {
        let chars = Array(text)
        var i = 0

        func skipWS() {
            while i < chars.count && chars[i].isWhitespace { i += 1 }
        }

        func parseString() throws -> String {
            guard i < chars.count && chars[i] == "\"" else {
                throw CoordinateError.malformedJSON("Expected string.")
            }
            i += 1
            var out = ""
            while i < chars.count {
                let c = chars[i]
                if c == "\"" {
                    i += 1
                    return out
                }
                if c == "\\" {
                    i += 1
                    guard i < chars.count else {
                        throw CoordinateError.malformedJSON("Unterminated escape in JSON string.")
                    }
                    let esc = chars[i]
                    switch esc {
                    case "\"", "\\", "/": out.append(esc); i += 1
                    case "b": out.append("\u{08}"); i += 1
                    case "f": out.append("\u{0C}"); i += 1
                    case "n": out.append("\n"); i += 1
                    case "r": out.append("\r"); i += 1
                    case "t": out.append("\t"); i += 1
                    case "u":
                        guard i + 4 < chars.count else {
                            throw CoordinateError.malformedJSON("Incomplete unicode escape.")
                        }
                        let hex = String(chars[(i + 1)...(i + 4)])
                        guard let scalarVal = UInt32(hex, radix: 16), let scalar = UnicodeScalar(scalarVal) else {
                            throw CoordinateError.malformedJSON("Invalid unicode escape \\u\(hex).")
                        }
                        out.unicodeScalars.append(scalar)
                        i += 5
                    default:
                        throw CoordinateError.malformedJSON("Invalid escape \\\(esc).")
                    }
                } else {
                    if c.asciiValue.map({ $0 < 0x20 }) == true {
                        throw CoordinateError.malformedJSON("Unescaped control character in JSON string.")
                    }
                    out.append(c)
                    i += 1
                }
            }
            throw CoordinateError.malformedJSON("Unterminated JSON string.")
        }

        func skipComposite(open: Character, close: Character) throws {
            var depth = 0
            var inStr = false
            while i < chars.count {
                let c = chars[i]
                if inStr {
                    if c == "\\" { i += 2; continue }
                    if c == "\"" { inStr = false }
                } else {
                    if c == "\"" { inStr = true }
                    else if c == open { depth += 1 }
                    else if c == close {
                        depth -= 1
                        i += 1
                        if depth == 0 { return }
                        continue
                    }
                }
                i += 1
            }
            throw CoordinateError.malformedJSON("Unterminated composite JSON value.")
        }

        func parseValue() throws -> JSONValue {
            skipWS()
            guard i < chars.count else {
                throw CoordinateError.malformedJSON("Unexpected end of JSON.")
            }
            let c = chars[i]
            if c == "\"" {
                return .string(try parseString())
            }
            if c == "{" {
                try skipComposite(open: "{", close: "}")
                return .other
            }
            if c == "[" {
                try skipComposite(open: "[", close: "]")
                return .other
            }
            let start = i
            while i < chars.count && !chars[i].isWhitespace && chars[i] != "," && chars[i] != "}" {
                i += 1
            }
            let token = String(chars[start..<i])
            if token == "true" { return .bool(true) }
            if token == "false" { return .bool(false) }
            if token == "null" { return .null }
            let lower = token.lowercased()
            if lower == "nan" || lower == "inf" || lower == "-inf" || lower == "+inf"
                || lower == "infinity" || lower == "-infinity" || lower == "+infinity" {
                throw CoordinateError.nonFiniteValue
            }
            guard !token.hasPrefix("+"), !token.hasPrefix(".") else {
                throw CoordinateError.malformedJSON("Invalid JSON number '\(token)'.")
            }
            guard let num = Double(token), num.isFinite else {
                throw CoordinateError.malformedJSON("Invalid JSON token '\(token)'.")
            }
            return .number(num)
        }

        skipWS()
        guard i < chars.count && chars[i] == "{" else {
            throw CoordinateError.malformedJSON("Expected '{'.")
        }
        i += 1
        var entries: [(String, JSONValue)] = []
        skipWS()
        if i < chars.count && chars[i] == "}" {
            i += 1
            skipWS()
            guard i == chars.count else { throw CoordinateError.malformedJSON("Trailing characters after JSON.") }
            return entries
        }

        while i < chars.count {
            skipWS()
            let key = try parseString()
            skipWS()
            guard i < chars.count && chars[i] == ":" else {
                throw CoordinateError.malformedJSON("Expected ':' after key '\(key)'.")
            }
            i += 1
            let val = try parseValue()
            entries.append((key, val))
            skipWS()
            guard i < chars.count else {
                throw CoordinateError.malformedJSON("Unterminated JSON object.")
            }
            if chars[i] == "}" {
                i += 1
                skipWS()
                guard i == chars.count else {
                    throw CoordinateError.malformedJSON("Trailing characters after JSON object.")
                }
                return entries
            }
            guard chars[i] == "," else {
                throw CoordinateError.malformedJSON("Expected ',' or '}' in JSON object.")
            }
            i += 1
        }
        throw CoordinateError.malformedJSON("Unterminated JSON object.")
    }

    // MARK: - FITS WCS & Amateur Headers

    static func parseFITSIfPresent(
        _ input: String,
        options: ParseOptions
    ) throws -> ParseOutcome? {
        let upper = input.uppercased()
        let hasWCSKeywords = upper.contains("CRVAL1") || upper.contains("CRVAL2")
            || upper.contains("CTYPE1") || upper.contains("CTYPE2")
        let hasAmateurKeywords = upper.contains("OBJCTRA") || upper.contains("OBJCTDEC")
        guard hasWCSKeywords || hasAmateurKeywords else {
            return nil
        }

        let cards = splitFITSCards(input)
        var kv: [String: String] = [:]
        var duplicateKeys: Set<String> = []
        for card in cards {
            guard let eqIdx = card.firstIndex(of: "=") else { continue }
            let key = card[..<eqIdx].trimmingCharacters(in: .whitespaces).uppercased()
            guard !key.isEmpty && key.count <= 8 else { continue }
            let rawRHS = String(card[card.index(after: eqIdx)...])
            let value = stripFITSCommentAndQuotes(rawRHS)
            if kv[key] != nil {
                duplicateKeys.insert(key)
            }
            kv[key] = value
        }

        // Check if primary WCS exists
        if kv.keys.contains(where: { $0.hasPrefix("CRVAL") || $0.hasPrefix("CTYPE") }) {
            return try parseFITSWCS(kv: kv, duplicateKeys: duplicateKeys, rawInput: input, options: options)
        }

        if hasAmateurKeywords {
            guard options.allowAmateurFITSKeywords else {
                throw CoordinateError.unsupportedCoordinateSystem("Amateur FITS keywords OBJCTRA/OBJCTDEC are disabled.")
            }
            guard let raRaw = kv["OBJCTRA"], let decRaw = kv["OBJCTDEC"] else {
                throw CoordinateError.missingCoordinateComponent("Both OBJCTRA and OBJCTDEC are required.")
            }
            let normRA = ScalarComponentParser.normalizeSymbols(in: raRaw, preserveProseApostrophes: false)
            let normDec = ScalarComponentParser.normalizeSymbols(in: decRaw, preserveProseApostrophes: false)
            let parsedRA = try ScalarComponentParser.parseRightAscension(
                normRA,
                allowDecimalComma: false,
                rangePolicy: options.rangePolicy,
                wrapExactUpperBound: options.wrapExactUpperBound
            )
            let parsedDec = try ScalarComponentParser.parseDeclination(normDec, allowDecimalComma: false)
            let frame = try resolveFITSFrame(kv: kv, suffix: "", defaultFrame: options.defaultFrame)
            let coord = try EquatorialCoordinate(
                raDegrees: parsedRA.valueInDegrees,
                decDegrees: parsedDec.valueInDegrees,
                frame: frame.frame,
                frameIsAssumed: frame.isAssumed,
                rangePolicy: options.rangePolicy,
                wrapExactUpperBound: options.wrapExactUpperBound
            )
            return .resolved(ParseCandidate(
                coordinate: coord,
                format: .fitsAmateur,
                raUnit: parsedRA.unit,
                raSourceUnitAssumed: !parsedRA.unitIsExplicit && parsedRA.style == .plainDecimal,
                frameEvidence: frame.isAssumed ? .assumedDefault : .explicitFITSMetadata,
                warnings: ["Non-standard amateur FITS keywords (OBJCTRA/OBJCTDEC); verify units and epoch."],
                assumptions: frame.assumptions,
                sourceSpans: [SourceSpan(startOffset: 0, endOffset: input.count, matchedText: input)],
                label: "FITS OBJCTRA/OBJCTDEC"
            ))
        }

        return nil
    }

    private static func splitFITSCards(_ input: String) -> [String] {
        if input.contains("\n") || input.contains("\r") {
            return input
                .components(separatedBy: .newlines)
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
        }
        // Concatenated 80-character FITS cards without newlines
        if input.count >= 80 && input.count % 80 == 0 {
            var cards: [String] = []
            var idx = input.startIndex
            while idx < input.endIndex {
                let end = input.index(idx, offsetBy: 80)
                cards.append(String(input[idx..<end]))
                idx = end
            }
            return cards
        }
        return [input]
    }

    private static func stripFITSCommentAndQuotes(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespaces)
        if trimmed.hasPrefix("'") {
            // Quoted string value: read until closing single quote (with '' unescaping)
            var out = ""
            var i = trimmed.index(after: trimmed.startIndex)
            while i < trimmed.endIndex {
                if trimmed[i] == "'" {
                    let next = trimmed.index(after: i)
                    if next < trimmed.endIndex && trimmed[next] == "'" {
                        out.append("'")
                        i = trimmed.index(after: next)
                    } else {
                        break
                    }
                } else {
                    out.append(trimmed[i])
                    i = trimmed.index(after: i)
                }
            }
            return out.trimmingCharacters(in: .whitespaces)
        }
        // Unquoted value: strip inline '/' comment
        if let slash = trimmed.firstIndex(of: "/") {
            return String(trimmed[..<slash]).trimmingCharacters(in: .whitespaces)
        }
        return trimmed
    }

    private static func parseFITSWCS(
        kv: [String: String],
        duplicateKeys: Set<String>,
        rawInput: String,
        options: ParseOptions
    ) throws -> ParseOutcome {
        // Detect primary "" and alternate WCS suffixes "A"..."Z" that have CRVAL1<s?> or CTYPE1<s?>
        var suffixes: [String] = []
        if kv["CRVAL1"] != nil || kv["CRVAL2"] != nil || kv["CTYPE1"] != nil || kv["CTYPE2"] != nil {
            suffixes.append("")
        }
        for scalar in UnicodeScalar("A").value...UnicodeScalar("Z").value {
            let s = String(UnicodeScalar(scalar)!)
            if kv["CRVAL1\(s)"] != nil && kv["CRVAL2\(s)"] != nil {
                suffixes.append(s)
            }
        }

        guard !suffixes.isEmpty else {
            throw CoordinateError.missingCoordinateComponent("Incomplete FITS WCS pair (missing CRVAL1 or CRVAL2).")
        }

        var candidates: [ParseCandidate] = []
        for suffix in suffixes {
            if let cand = try buildFITSWCSCandidate(
                kv: kv,
                duplicateKeys: duplicateKeys,
                suffix: suffix,
                rawInput: rawInput,
                options: options
            ) {
                candidates.append(cand)
            }
        }

        if candidates.count == 1 {
            return .resolved(candidates[0])
        } else if candidates.count > 1 {
            return .ambiguous(
                reason: .alternateFITSWorldCoordinateSystems,
                candidates: candidates,
                diagnostics: ["Multiple FITS WCS descriptions found (primary and alternate \(suffixes.filter { !$0.isEmpty }.joined(separator: ", ")))."]
            )
        } else {
            throw CoordinateError.missingCoordinateComponent("Incomplete FITS WCS coordinate pair.")
        }
    }

    private static func buildFITSWCSCandidate(
        kv: [String: String],
        duplicateKeys: Set<String>,
        suffix: String,
        rawInput: String,
        options: ParseOptions
    ) throws -> ParseCandidate? {
        let crval1Key = "CRVAL1\(suffix)"
        let crval2Key = "CRVAL2\(suffix)"
        if duplicateKeys.contains(crval1Key) || duplicateKeys.contains(crval2Key) {
            throw CoordinateError.duplicateOrConflictingFields("Duplicate \(crval1Key) or \(crval2Key) card in FITS header.")
        }
        guard let v1Raw = kv[crval1Key], let v2Raw = kv[crval2Key] else {
            throw CoordinateError.missingCoordinateComponent("Both \(crval1Key) and \(crval2Key) are required.")
        }
        try ScalarComponentParser.rejectNonFiniteTokens(in: v1Raw)
        try ScalarComponentParser.rejectNonFiniteTokens(in: v2Raw)
        guard let val1 = ScalarComponentParser.parseDecimalNumber(v1Raw, allowDecimalComma: false),
              let val2 = ScalarComponentParser.parseDecimalNumber(v2Raw, allowDecimalComma: false) else {
            throw CoordinateError.invalidSyntax("Invalid numeric FITS CRVAL value.")
        }

        let ctype1 = kv["CTYPE1\(suffix)"]?.uppercased()
        let ctype2 = kv["CTYPE2\(suffix)"]?.uppercased()
        let cunit1 = kv["CUNIT1\(suffix)"]?.lowercased() ?? "deg"
        let cunit2 = kv["CUNIT2\(suffix)"]?.lowercased() ?? "deg"

        var raRaw = val1
        var decRaw = val2
        var raUnitStr = cunit1
        var decUnitStr = cunit2
        var axisAssumed = false
        var warnings: [String] = []
        var assumptions: [String] = []

        if let t1 = ctype1, let t2 = ctype2 {
            let t1IsRA = t1.hasPrefix("RA--") || t1 == "RA"
            let t1IsDec = t1.hasPrefix("DEC-") || t1 == "DEC"
            let t2IsRA = t2.hasPrefix("RA--") || t2 == "RA"
            let t2IsDec = t2.hasPrefix("DEC-") || t2 == "DEC"

            if t1IsRA && t2IsDec {
                // Standard order
            } else if t1IsDec && t2IsRA {
                raRaw = val2
                decRaw = val1
                raUnitStr = cunit2
                decUnitStr = cunit1
            } else {
                throw CoordinateError.unsupportedCoordinateSystem("Non-equatorial FITS CTYPE axes: '\(t1)', '\(t2)'.")
            }
        } else if ctype1 != nil || ctype2 != nil {
            throw CoordinateError.missingMetadata("Incomplete CTYPE metadata: both CTYPE1 and CTYPE2 are required when one is specified.")
        } else {
            axisAssumed = true
            warnings.append("Conditional equatorial WCS: CTYPE1/CTYPE2 absent; axis order (RA, Dec), degree units, and frame are assumed.")
            assumptions.append("Assumed CRVAL1 = RA (deg) and CRVAL2 = Dec (deg) because CTYPE metadata is missing.")
        }

        let raDeg = try convertFITSUnitToDegrees(raRaw, unit: raUnitStr)
        let decDeg = try convertFITSUnitToDegrees(decRaw, unit: decUnitStr)

        let frameRes = try resolveFITSFrame(kv: kv, suffix: suffix, defaultFrame: options.defaultFrame)
        assumptions.append(contentsOf: frameRes.assumptions)

        let coord = try EquatorialCoordinate(
            raDegrees: raDeg,
            decDegrees: decDeg,
            frame: frameRes.frame,
            frameIsAssumed: frameRes.isAssumed,
            rangePolicy: options.rangePolicy,
            wrapExactUpperBound: options.wrapExactUpperBound
        )

        let tag = suffix.isEmpty ? "Primary" : "Alternate '\(suffix)'"
        return ParseCandidate(
            coordinate: coord,
            format: .fitsWCS,
            raUnit: .degrees,
            raSourceUnitAssumed: axisAssumed,
            frameEvidence: frameRes.isAssumed ? .assumedDefault : .explicitFITSMetadata,
            warnings: warnings,
            assumptions: assumptions,
            sourceSpans: [SourceSpan(startOffset: 0, endOffset: rawInput.count, matchedText: rawInput)],
            label: "FITS WCS (\(tag))"
        )
    }

    private static func convertFITSUnitToDegrees(_ value: Double, unit: String) throws -> Double {
        switch unit.trimmingCharacters(in: .whitespaces).lowercased() {
        case "deg", "degree", "degrees", "":
            return value
        case "rad", "radian", "radians":
            return value * 180.0 / Double.pi
        case "arcmin":
            return value / 60.0
        case "arcsec":
            return value / 3600.0
        default:
            throw CoordinateError.unsupportedCoordinateSystem("Unsupported FITS CUNIT '\(unit)'.")
        }
    }

    private static func resolveFITSFrame(
        kv: [String: String],
        suffix: String,
        defaultFrame: ReferenceFrame
    ) throws -> (frame: ReferenceFrame, isAssumed: Bool, assumptions: [String]) {
        let radesysRaw = (kv["RADESYS\(suffix)"] ?? kv["RADECSYS\(suffix)"] ?? kv["RADESYS"] ?? kv["RADECSYS"])?.uppercased()
        let equinoxRaw = kv["EQUINOX\(suffix)"] ?? kv["EQUINOX"]
        let equinoxVal = equinoxRaw.flatMap { ScalarComponentParser.parseDecimalNumber($0, allowDecimalComma: false) }

        if let r = radesysRaw {
            switch r {
            case "ICRS":
                if let eq = equinoxVal, abs(eq - 2000.0) > 1e-6 {
                    throw CoordinateError.unsupportedFrame("Contradictory FITS metadata: RADESYS=ICRS with EQUINOX=\(eq).")
                }
                return (.icrs, false, [])
            case "FK5":
                if let eq = equinoxVal, abs(eq - 2000.0) > 1e-6 {
                    throw CoordinateError.unsupportedFrame("FK5 with EQUINOX=\(eq) (non-J2000) is unsupported.")
                }
                return (.fk5J2000, false, [])
            case "FK4", "FK4-NO-E":
                if let eq = equinoxVal, abs(eq - 1950.0) > 1e-6 {
                    throw CoordinateError.unsupportedFrame("FK4 with EQUINOX=\(eq) (non-B1950) is unsupported.")
                }
                return (.fk4B1950, false, [])
            default:
                throw CoordinateError.unsupportedFrame("Unsupported FITS RADESYS '\(r)'.")
            }
        }

        if let eq = equinoxVal {
            if abs(eq - 2000.0) <= 1e-6 {
                return (.fk5J2000, false, [])
            } else if abs(eq - 1950.0) <= 1e-6 {
                return (.fk4B1950, false, [])
            } else {
                throw CoordinateError.unsupportedFrame("Unsupported FITS EQUINOX=\(eq).")
            }
        }

        // Bare CRVAL without RADESYS/EQUINOX
        return (defaultFrame, true, ["Assumed reference frame \(defaultFrame.displayName) (RADESYS/EQUINOX omitted)."])
    }

    // MARK: - Named Fields (`RA=... DEC=...`, `R.A.: ... Dec: ...`)

    static func parseNamedFieldsIfPresent(
        _ normalized: String,
        original: String,
        options: ParseOptions
    ) throws -> ParseOutcome? {
        // Match labeled fields anywhere if they look like structured key=value / key: value pairs
        // Avoid triggering on full-sentence prose handled by free-text parser unless strictly two fields.
        let pattern = #"(?i)(?:^|[\s,;])(R\.?\s*A\.?|RIGHT[\s_]*ASCENSION|DEC(?:L(?:INATION)?)?)\s*(?:=|:)\s*"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let ns = normalized as NSString
        let matches = regex.matches(in: normalized, range: NSRange(location: 0, length: ns.length))
        guard matches.count >= 2 else { return nil }

        // Ensure the string doesn't contain substantial prose before the first label
        let firstLoc = matches[0].range.location
        let prefix = ns.substring(to: firstLoc).trimmingCharacters(in: .whitespacesAndNewlines)
        if !prefix.isEmpty && ReferenceFrame.parseIdentifier(prefix) == nil {
            return nil
        }

        var raRaw: String?
        var decRaw: String?
        var raCount = 0
        var decCount = 0

        for idx in matches.indices {
            let key = ns.substring(with: matches[idx].range(at: 1)).lowercased().replacingOccurrences(of: ".", with: "").replacingOccurrences(of: " ", with: "")
            let valStart = matches[idx].range.location + matches[idx].range.length
            let valEnd = (idx + 1 < matches.count) ? matches[idx + 1].range.location : ns.length
            var val = ns.substring(with: NSRange(location: valStart, length: valEnd - valStart))
                .trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ",;")))

            // Strip trailing frame tag if on last value
            if idx + 1 == matches.count {
                val = val.trimmingCharacters(in: .whitespacesAndNewlines)
            }

            if key.hasPrefix("ra") || key.hasPrefix("right") {
                raCount += 1
                raRaw = val
            } else if key.hasPrefix("dec") {
                decCount += 1
                decRaw = val
            }
        }

        if raCount > 1 || decCount > 1 {
            throw CoordinateError.duplicateOrConflictingFields("Duplicate RA or Dec labels in named fields.")
        }
        guard let r = raRaw, let d = decRaw else {
            return nil
        }

        let (cleanDec, inlineFrame) = CoordinateParser.extractTrailingFrameTag(from: d)
        let resolvedFrame = inlineFrame ?? options.defaultFrame
        let frameIsAssumed = (inlineFrame == nil)

        let parsedRA = try ScalarComponentParser.parseRightAscension(
            r,
            allowDecimalComma: options.allowDecimalComma,
            rangePolicy: options.rangePolicy,
            wrapExactUpperBound: options.wrapExactUpperBound
        )
        let parsedDec = try ScalarComponentParser.parseDeclination(cleanDec, allowDecimalComma: options.allowDecimalComma)

        return try CoordinateParser.assembleOutcome(
            ra: parsedRA,
            dec: parsedDec,
            format: .namedFields,
            frame: resolvedFrame,
            frameIsAssumed: frameIsAssumed,
            frameEvidence: inlineFrame != nil ? .explicitInlineTag : .assumedDefault,
            spanText: original,
            options: options
        )
    }
}
