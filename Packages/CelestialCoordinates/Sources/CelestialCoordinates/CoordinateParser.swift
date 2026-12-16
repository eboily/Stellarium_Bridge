import Foundation

/// Deterministic equatorial coordinate parser supporting structured, compact, and
/// prose-embedded coordinate notations without runtime LLM calls.
public struct CoordinateParser: Sendable {
    public init() {}

    /// Parses `input` deterministically under `options`.
    public func parse(_ input: String, options: ParseOptions = ParseOptions()) throws -> ParseOutcome {
        let byteCount = input.utf8.count
        guard byteCount <= options.maxInputBytes else {
            throw CoordinateError.inputTooLarge(bytes: byteCount, limit: options.maxInputBytes)
        }

        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw CoordinateError.emptyInput
        }

        // 1. Reject explicit non-equatorial coordinate systems early
        try rejectUnsupportedCoordinateSystems(trimmed)

        // 2. Structured formats (CSV-escaped JSON, JSON, FITS)
        if let jsonOutcome = try StructuredFormatParsers.parseJSONOrCSVJSON(trimmed, options: options) {
            return jsonOutcome
        }
        if let fitsOutcome = try StructuredFormatParsers.parseFITSIfPresent(trimmed, options: options) {
            return fitsOutcome
        }

        // 3. Normalize harmless Unicode variants contextually
        let normalized = ScalarComponentParser.normalizeSymbols(in: trimmed, preserveProseApostrophes: true)

        // 4. Named fields (`RA=350.20125 DEC=61.201667`)
        if let namedOutcome = try StructuredFormatParsers.parseNamedFieldsIfPresent(
            normalized,
            original: trimmed,
            options: options
        ) {
            return namedOutcome
        }

        // 5. Direct coordinate pair (with optional prefix/suffix/parenthesized frame tag)
        if let directOutcome = try parseDirectPairIfApplicable(normalized, original: trimmed, options: options) {
            return directOutcome
        }

        // 6. Prose / free-text labeled coordinate extraction (`Located at RA ... and Dec ...`)
        if let freeTextOutcome = try parseFreeText(normalized, original: trimmed, options: options) {
            return freeTextOutcome
        }

        throw CoordinateError.invalidSyntax("Could not identify a valid equatorial RA/Dec coordinate pair.")
    }

    // MARK: - Unsupported Non-Equatorial Systems & Catalog ID Guards

    private func rejectUnsupportedCoordinateSystems(_ input: String) throws {
        let lower = input.lowercased()
        let patterns = [
            #"(?:^|\b)(?:galactic|glon|glat)\b"#,
            #"(?:^|\b)(?:ecliptic|elon|elat)\b"#,
            #"(?:^|\b)(?:alt[\s/]*az|azimuth|altitude)\b"#,
            #"(?:^|\b)l\s*=\s*[-+]?\d+(?:\.\d+)?\s*[,;\s]+b\s*=\s*[-+]?\d+"#,
            #"(?:^|\b)az\s*=\s*[-+]?\d+(?:\.\d+)?\s*[,;\s]+alt\s*=\s*[-+]?\d+"#
        ]
        for pattern in patterns {
            if lower.range(of: pattern, options: .regularExpression) != nil {
                throw CoordinateError.unsupportedCoordinateSystem(
                    "Non-equatorial coordinate systems (Galactic, Ecliptic, Alt/Az) are not supported in v1."
                )
            }
        }
    }

    // MARK: - Direct Coordinate Pair Parsing

    private func parseDirectPairIfApplicable(
        _ normalized: String,
        original: String,
        options: ParseOptions
    ) throws -> ParseOutcome? {
        let (stripped, inlineFrame) = Self.extractFrameTag(from: normalized)
        let core = stripped.trimmingCharacters(in: .whitespacesAndNewlines)

        // Reject compact IAU J-designations (`2MASS J23204830+6112060`, `J232048.3+611206`)
        if isCatalogJDesignation(core) {
            throw CoordinateError.invalidSyntax("Input appears to be a catalog identifier rather than explicit coordinates.")
        }

        // Must not be long natural-language prose (check if there are labeled RA/Dec words)
        let lowerCore = core.lowercased()
        if lowerCore.contains("located") || lowerCore.contains("ra ") || lowerCore.contains("dec ") {
            // Let named-fields or free-text handle labeled prose unless no prose words exist
            if lowerCore.range(of: #"\b(ra|r\.a\.|dec|declination)\b"#, options: .regularExpression) != nil {
                return nil
            }
        }

        guard let split = splitRADecPair(core, allowDecimalComma: options.allowDecimalComma) else {
            return nil
        }

        let resolvedFrame = inlineFrame ?? options.defaultFrame
        let frameIsAssumed = (inlineFrame == nil)
        let frameEvidence: FrameEvidence = (inlineFrame != nil) ? .explicitInlineTag : .assumedDefault

        let parsedRA = try ScalarComponentParser.parseRightAscension(
            split.ra,
            allowDecimalComma: options.allowDecimalComma,
            rangePolicy: options.rangePolicy,
            wrapExactUpperBound: options.wrapExactUpperBound
        )
        let parsedDec = try ScalarComponentParser.parseDeclination(
            split.dec,
            allowDecimalComma: options.allowDecimalComma
        )

        let format = classifyFormat(
            ra: parsedRA,
            dec: parsedDec,
            usedSlashSeparator: split.usedSlashSeparator
        )

        return try Self.assembleOutcome(
            ra: parsedRA,
            dec: parsedDec,
            format: format,
            frame: resolvedFrame,
            frameIsAssumed: frameIsAssumed,
            frameEvidence: frameEvidence,
            spanText: original,
            options: options
        )
    }

    private struct PairSplit {
        let ra: String
        let dec: String
        let usedSlashSeparator: Bool
    }

    private func splitRADecPair(_ core: String, allowDecimalComma: Bool) -> PairSplit? {
        // 1. Explicit slash separator: "23h20m48.3s / +61°12′06″"
        if let slashIdx = core.firstIndex(of: "/") {
            let left = String(core[..<slashIdx]).trimmingCharacters(in: .whitespacesAndNewlines)
            let right = String(core[core.index(after: slashIdx)...]).trimmingCharacters(in: .whitespacesAndNewlines)
            if !left.isEmpty && !right.isEmpty && !right.contains("/") {
                return PairSplit(ra: left, dec: right, usedSlashSeparator: true)
            }
            return nil
        }

        // 2. Explicit semicolon separator: "350,20125; +61,201667"
        if let semiIdx = core.firstIndex(of: ";") {
            let left = String(core[..<semiIdx]).trimmingCharacters(in: .whitespacesAndNewlines)
            let right = String(core[core.index(after: semiIdx)...]).trimmingCharacters(in: .whitespacesAndNewlines)
            if !left.isEmpty && !right.isEmpty && !right.contains(";") {
                return PairSplit(ra: left, dec: right, usedSlashSeparator: false)
            }
            return nil
        }

        // 3. Single comma separator (or comma with whitespace when unambiguous)
        let commaIndices = core.indices.filter { core[$0] == "," }
        if commaIndices.count == 1 {
            let idx = commaIndices[0]
            let left = String(core[..<idx]).trimmingCharacters(in: .whitespacesAndNewlines)
            let right = String(core[core.index(after: idx)...]).trimmingCharacters(in: .whitespacesAndNewlines)
            // Treat as pair delimiter unless `allowDecimalComma` and there is no whitespace after comma and units exist on both sides
            let afterComma = core.index(after: idx)
            let hasWhitespaceAfterComma = afterComma < core.endIndex && core[afterComma].isWhitespace
            if hasWhitespaceAfterComma || !allowDecimalComma || left.contains(".") || right.contains(".") {
                if !left.isEmpty && !right.isEmpty {
                    return PairSplit(ra: left, dec: right, usedSlashSeparator: false)
                }
            }
            // Wait: if someone writes "350.20125,61.201667", left has "." so it splits above;
            // if someone writes "12,5, 45,3", commaIndices.count == 3 (handled below or rejected!).
            // If someone writes "350,61" without space, split as pair if both are integer-like or signed.
            if !left.isEmpty && !right.isEmpty {
                return PairSplit(ra: left, dec: right, usedSlashSeparator: false)
            }
        } else if commaIndices.count == 3, allowDecimalComma {
            // Localized decimal-comma pair separated by comma+space: "350,20125, +61,201667"
            // Split at the middle comma followed by whitespace.
            if let midRange = core.range(of: #",\s+"#, options: .regularExpression) {
                let left = String(core[..<midRange.lowerBound]).trimmingCharacters(in: .whitespaces)
                let right = String(core[midRange.upperBound...]).trimmingCharacters(in: .whitespaces)
                if !left.isEmpty && !right.isEmpty {
                    return PairSplit(ra: left, dec: right, usedSlashSeparator: false)
                }
            }
        } else if commaIndices.count > 1 {
            return nil
        }

        // 4. Signed Dec boundary: e.g. "23h20m48.3s +61°12′06″" or "23 20 48.3 +61 12 06" or "350.20125° +61.201667°"
        if let signedBoundary = findSignedDecBoundary(in: core) {
            let left = String(core[..<signedBoundary]).trimmingCharacters(in: .whitespacesAndNewlines)
            let right = String(core[signedBoundary...]).trimmingCharacters(in: .whitespacesAndNewlines)
            if !left.isEmpty && !right.isEmpty {
                return PairSplit(ra: left, dec: right, usedSlashSeparator: false)
            }
        }

        // 5. Unit boundary between RA (`s`, `h`, `m`, `°`, `'`, `"`) and unsigned Dec
        if let unitBoundary = findUnitBoundary(in: core) {
            let left = String(core[..<unitBoundary]).trimmingCharacters(in: .whitespacesAndNewlines)
            let right = String(core[unitBoundary...]).trimmingCharacters(in: .whitespacesAndNewlines)
            if !left.isEmpty && !right.isEmpty {
                return PairSplit(ra: left, dec: right, usedSlashSeparator: false)
            }
        }

        // 6. Whitespace-only pair of two plain tokens: "350.20125 61.201667" or "23:20:48.3 61:12:06"
        let tokens = core.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        if tokens.count == 2 {
            return PairSplit(ra: tokens[0], dec: tokens[1], usedSlashSeparator: false)
        }

        // 7. SIMBAD 6-token unsigned pair: "23 20 48.3 61 12 06"
        if tokens.count == 6 && tokens.allSatisfy({ $0.allSatisfy({ $0.isNumber || $0 == "." || $0 == "+" || $0 == "-" }) }) {
            let left = tokens[0..<3].joined(separator: " ")
            let right = tokens[3..<6].joined(separator: " ")
            return PairSplit(ra: left, dec: right, usedSlashSeparator: false)
        }

        return nil
    }

    private func findSignedDecBoundary(in core: String) -> String.Index? {
        let chars = Array(core.unicodeScalars)
        // Skip index 0 (which could be leading + or - on RA).
        // Also skip +/- right after 'e', 'E', 'd', 'D' scientific exponent.
        var lastBoundaryOffset: Int?
        for i in 1..<chars.count {
            let ch = chars[i]
            if ch == "+" || ch == "-" {
                let prev = chars[i - 1]
                if prev == " " || prev == "\t" || prev == "\n" || prev == "\r" {
                    // Confirm there is a digit ahead
                    if i + 1 < chars.count {
                        lastBoundaryOffset = i
                    }
                }
            }
        }
        guard let offset = lastBoundaryOffset else { return nil }
        let idx = core.unicodeScalars.index(core.unicodeScalars.startIndex, offsetBy: offset)
        return idx
    }

    private func findUnitBoundary(in core: String) -> String.Index? {
        // Look for whitespace following a terminal RA unit (`h`, `s`, `°`, `'`, `"`, `m`)
        // where the remainder starts with a digit or sign.
        let pattern = #"([hs°'\"m])\s+([+-]?\d)"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) else { return nil }
        let ns = core as NSString
        let matches = regex.matches(in: core, range: NSRange(location: 0, length: ns.length))
        // Pick the split whose left side contains an RA-plausible unit and doesn't leave right side empty.
        for m in matches {
            let splitLoc = m.range(at: 2).location
            let left = ns.substring(to: splitLoc).trimmingCharacters(in: .whitespaces)
            let right = ns.substring(from: splitLoc).trimmingCharacters(in: .whitespaces)
            let lowerLeft = left.lowercased()
            // Avoid splitting inside `23h 20m 30s` at `23h ` when `20m 30s` follows!
            if lowerLeft.hasSuffix("h") && (right.lowercased().contains("m") || right.lowercased().contains("s")) {
                // Only split after `h` if right is Dec (contains °, d, or no 'm' before second number)
                if !right.lowercased().contains("°") && !right.lowercased().contains("d") {
                    continue
                }
            }
            if lowerLeft.hasSuffix("m") && right.lowercased().hasPrefix("0") == false {
                // If left doesn't have 'h' or has 'h' and right has 's' without another coord, skip
                let rightLower = right.lowercased()
                if rightLower.range(of: #"^\d+(?:\.\d+)?s\b"#, options: .regularExpression) != nil {
                    continue
                }
            }
            if let range = Range(NSRange(location: splitLoc, length: 0), in: core) {
                return range.lowerBound
            }
        }
        return nil
    }

    // MARK: - Free-Text Extraction

    private func parseFreeText(
        _ normalized: String,
        original: String,
        options: ParseOptions
    ) throws -> ParseOutcome? {
        // Reject bare catalog designations if that's all the text is
        if isCatalogJDesignation(normalized) {
            throw CoordinateError.invalidSyntax("Catalog J-designation is not an explicit coordinate pair.")
        }

        // Match labeled RA ... Dec ... pairs in prose without spanning unrelated dates/times.
        let raTokenPattern = #"(?:\d{1,2}\s*h\s*\d{1,2}(?:\.\d+)?\s*m(?:\s*\d{1,2}(?:\.\d+)?\s*s)?|\d{1,2}:\d{2}(?::\d{2}(?:\.\d+)?)?|[+-]?\d{1,3}(?:\.\d+)?(?:[eEdD][+-]?\d+)?\s*(?:°|deg|hr|hrs|h)?)"#
        let decTokenPattern = #"(?:[+-]?\d{1,2}\s*(?:°|d)\s*\d{1,2}(?:\.\d+)?\s*(?:'|m)(?:\s*\d{1,2}(?:\.\d+)?\s*(?:"|s))?|[+-]?\d{1,2}:\d{2}(?::\d{2}(?:\.\d+)?)?|[+-]?\d{1,2}(?:\.\d+)?(?:[eEdD][+-]?\d+)?\s*(?:°|deg|d)?)"#
        let pairPattern = #"(?i)\b(?:R\.?\s*A\.?|Right\s+Ascension)\s*(?:=|:|\bis\b|\bat\b)?\s*(\#(raTokenPattern))\s*(?:,|;|/|\band\b|\bwith\b|\s)\s*(?:Dec(?:lination)?)\s*(?:=|:|\bis\b)?\s*(\#(decTokenPattern))(?:\s*\(\s*(ICRS|J2000(?:\.0)?|FK5|FK4|B1950(?:\.0)?|JNow)\s*\))?"#

        guard let regex = try? NSRegularExpression(pattern: pairPattern) else { return nil }
        let ns = normalized as NSString
        let matches = regex.matches(in: normalized, range: NSRange(location: 0, length: ns.length))
        guard !matches.isEmpty else { return nil }

        var candidates: [ParseCandidate] = []
        for match in matches {
            let raStr = ns.substring(with: match.range(at: 1))
            let decStr = ns.substring(with: match.range(at: 2))
            let frameTagStr = match.range(at: 3).location != NSNotFound ? ns.substring(with: match.range(at: 3)) : nil

            let parsedFrame: ReferenceFrame?
            if let f = frameTagStr {
                guard let resolved = ReferenceFrame.parseIdentifier(f) else {
                    throw CoordinateError.unsupportedFrame(f)
                }
                parsedFrame = resolved
            } else {
                parsedFrame = nil
            }

            let resolvedFrame = parsedFrame ?? options.defaultFrame
            let frameIsAssumed = (parsedFrame == nil)

            let parsedRA = try ScalarComponentParser.parseRightAscension(
                raStr,
                allowDecimalComma: options.allowDecimalComma,
                rangePolicy: options.rangePolicy,
                wrapExactUpperBound: options.wrapExactUpperBound
            )
            let parsedDec = try ScalarComponentParser.parseDeclination(
                decStr,
                allowDecimalComma: options.allowDecimalComma
            )

            let matchedText = ns.substring(with: match.range)
            let span = SourceSpan(
                startOffset: match.range.location,
                endOffset: match.range.location + match.range.length,
                matchedText: matchedText
            )

            let outcome = try Self.assembleOutcome(
                ra: parsedRA,
                dec: parsedDec,
                format: .freeText,
                frame: resolvedFrame,
                frameIsAssumed: frameIsAssumed,
                frameEvidence: parsedFrame != nil ? .explicitInlineTag : .assumedDefault,
                spanText: matchedText,
                customSpan: span,
                options: options
            )
            switch outcome {
            case let .resolved(cand):
                candidates.append(cand)
            case let .ambiguous(_, cands, _):
                candidates.append(contentsOf: cands)
            }
        }

        if candidates.count == 1 {
            return .resolved(candidates[0])
        } else if candidates.count > 1 {
            return .ambiguous(
                reason: matches.count > 1 ? .multipleCoordinatePairs : .unlabeledDecimalRA,
                candidates: candidates,
                diagnostics: ["Found \(matches.count) coordinate pair(s) in free text; selection required."]
            )
        }
        return nil
    }

    // MARK: - Helpers

    private func isCatalogJDesignation(_ s: String) -> Bool {
        let pattern = #"^(?:(?:2MASS|SDSS|WISEA|WISE|PSO|NVSS|FIRST|SWIFT|PSR|IGR|XMMU|CXOU|RX|UGC|NGC|IC|PGC)\s+)?J?\d{6,8}(?:\.\d+)?[+-]\d{6,7}(?:\.\d+)?$"#
        if s.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil {
            return true
        }
        return false
    }

    private func classifyFormat(
        ra: ParsedScalarComponent,
        dec: ParsedScalarComponent,
        usedSlashSeparator: Bool
    ) -> CoordinateFormat {
        if usedSlashSeparator {
            return .slashSeparated
        }
        if ra.style == .decimalMinutesHours || dec.style == .decimalMinutesDegrees {
            return .decimalMinutes
        }
        if ra.style == .explicitHoursDecimal && (dec.style == .explicitDegreesDecimal || dec.style == .plainDecimal) {
            return .decimalHours
        }
        if ra.style == .explicitDegreesDecimal && (dec.style == .explicitDegreesDecimal || dec.style == .plainDecimal) {
            return .explicitDegrees
        }
        if ra.style == .plainDecimal && dec.style == .plainDecimal {
            return .decimalDegrees
        }
        if ra.style == .colonSexagesimal && dec.style == .colonSexagesimal {
            return .colonSeparated
        }
        if ra.style == .spaceSexagesimal && dec.style == .spaceSexagesimal {
            return .simbad
        }
        if ra.style == .sexagesimalHMSLetters && dec.style == .sexagesimalDMSLetters {
            return .hmsDMSLetters
        }
        if ra.style == .sexagesimalHMSLetters && dec.style == .sexagesimalDMSSymbols {
            return .hmsDMSSymbols
        }
        if ra.style == .sexagesimalDMSSymbols && dec.style == .sexagesimalDMSSymbols {
            return .hmsDMSSymbols
        }
        return .mixedSexagesimalDecimal
    }

    static func extractFrameTag(from input: String) -> (stripped: String, frame: ReferenceFrame?) {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)

        // Check parenthesized suffix: "... (J2000)" or "... (ICRS)"
        if let parenRegex = try? NSRegularExpression(
            pattern: #"\(\s*(ICRS|J2000(?:\.0)?|FK5(?:\s*J2000(?:\.0)?)?|FK4(?:\s*B1950(?:\.0)?)?|B1950(?:\.0)?|JNow)\s*\)$"#,
            options: .caseInsensitive
        ) {
            let ns = trimmed as NSString
            if let m = parenRegex.firstMatch(in: trimmed, range: NSRange(location: 0, length: ns.length)) {
                let tag = ns.substring(with: m.range(at: 1))
                if let frame = ReferenceFrame.parseIdentifier(tag) {
                    let prefix = ns.substring(to: m.range.location).trimmingCharacters(in: .whitespacesAndNewlines)
                    return (prefix, frame)
                }
            }
        }

        // Check prefix tag: "ICRS 350.20125 +61.201667" or "J2000: ..."
        if let prefixRegex = try? NSRegularExpression(
            pattern: #"^(ICRS|J2000(?:\.0)?|FK5|FK4|B1950(?:\.0)?|JNow)\b[\s:,/-]*(.+)$"#,
            options: .caseInsensitive
        ) {
            let ns = trimmed as NSString
            if let m = prefixRegex.firstMatch(in: trimmed, range: NSRange(location: 0, length: ns.length)) {
                let tag = ns.substring(with: m.range(at: 1))
                let rest = ns.substring(with: m.range(at: 2)).trimmingCharacters(in: .whitespacesAndNewlines)
                if let frame = ReferenceFrame.parseIdentifier(tag), !rest.isEmpty {
                    return (rest, frame)
                }
            }
        }

        // Check bare trailing token: "... J2000"
        return extractTrailingFrameTag(from: trimmed)
    }

    static func extractTrailingFrameTag(from input: String) -> (stripped: String, frame: ReferenceFrame?) {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if let suffixRegex = try? NSRegularExpression(
            pattern: #"\s+(ICRS|J2000(?:\.0)?|FK5|FK4|B1950(?:\.0)?|JNow)$"#,
            options: .caseInsensitive
        ) {
            let ns = trimmed as NSString
            if let m = suffixRegex.firstMatch(in: trimmed, range: NSRange(location: 0, length: ns.length)) {
                let tag = ns.substring(with: m.range(at: 1))
                if let frame = ReferenceFrame.parseIdentifier(tag) {
                    let prefix = ns.substring(to: m.range.location).trimmingCharacters(in: .whitespacesAndNewlines)
                    return (prefix, frame)
                }
            }
        }
        return (trimmed, nil)
    }

    static func assembleOutcome(
        ra: ParsedScalarComponent,
        dec: ParsedScalarComponent,
        format: CoordinateFormat,
        frame: ReferenceFrame,
        frameIsAssumed: Bool,
        frameEvidence: FrameEvidence,
        spanText: String,
        customSpan: SourceSpan? = nil,
        options: ParseOptions
    ) throws -> ParseOutcome {
        let span = customSpan ?? SourceSpan(startOffset: 0, endOffset: spanText.count, matchedText: spanText)
        var baseAssumptions: [String] = []
        if frameIsAssumed {
            baseAssumptions.append("Assumed reference frame \(frame.displayName) (none specified in input).")
        }

        // Check unlabeled decimal RA ambiguity: 0 <= ra < 24 and plainDecimal without explicit unit
        let isUnlabeledDecimalRA = !ra.unitIsExplicit && ra.style == .plainDecimal && ra.valueInDegrees >= 0.0 && ra.valueInDegrees < 24.0
        if isUnlabeledDecimalRA {
            let degCoord = try EquatorialCoordinate(
                raDegrees: ra.valueInDegrees,
                decDegrees: dec.valueInDegrees,
                frame: frame,
                frameIsAssumed: frameIsAssumed,
                rangePolicy: options.rangePolicy,
                wrapExactUpperBound: options.wrapExactUpperBound
            )
            let hourCoord = try EquatorialCoordinate(
                raDegrees: ra.valueInDegrees * 15.0,
                decDegrees: dec.valueInDegrees,
                frame: frame,
                frameIsAssumed: frameIsAssumed,
                rangePolicy: options.rangePolicy,
                wrapExactUpperBound: options.wrapExactUpperBound
            )

            let degCandidate = ParseCandidate(
                coordinate: degCoord,
                format: format,
                raUnit: .degrees,
                raSourceUnitAssumed: true,
                frameEvidence: frameEvidence,
                warnings: ["Unlabeled decimal RA (\(ra.valueInDegrees)) is < 24 and could mean hours (\(ra.valueInDegrees * 15.0)°)."],
                assumptions: baseAssumptions + ["Interpreted unlabeled decimal RA as degrees."],
                sourceSpans: [span],
                label: "RA as Degrees (\(degCoord.formattedRADecimalDegrees(fractionDigits: 6))°)"
            )
            let hourCandidate = ParseCandidate(
                coordinate: hourCoord,
                format: format,
                raUnit: .hours,
                raSourceUnitAssumed: true,
                frameEvidence: frameEvidence,
                warnings: ["Unlabeled decimal RA (\(ra.valueInDegrees)) is < 24 and could mean degrees (\(ra.valueInDegrees)°)."],
                assumptions: baseAssumptions + ["Interpreted unlabeled decimal RA as hours (\(ra.valueInDegrees)h = \(hourCoord.formattedRADecimalDegrees(fractionDigits: 6))°)."],
                sourceSpans: [span],
                label: "RA as Hours (\(ra.valueInDegrees)h = \(hourCoord.formattedRADecimalDegrees(fractionDigits: 6))°)"
            )

            switch options.unlabeledDecimalRAPolicy {
            case .ambiguous:
                return .ambiguous(
                    reason: .unlabeledDecimalRA,
                    candidates: [degCandidate, hourCandidate],
                    diagnostics: ["Unlabeled numeric RA \(ra.valueInDegrees) is valid as both degrees and hours."]
                )
            case .preferDegrees:
                return .resolved(degCandidate)
            case .preferHours:
                return .resolved(hourCandidate)
            }
        }

        let finalCoord = try EquatorialCoordinate(
            raDegrees: ra.valueInDegrees,
            decDegrees: dec.valueInDegrees,
            frame: frame,
            frameIsAssumed: frameIsAssumed,
            rangePolicy: options.rangePolicy,
            wrapExactUpperBound: options.wrapExactUpperBound
        )
        var warnings: [String] = []
        var assumptions = baseAssumptions
        var raUnitAssumed = false
        if !ra.unitIsExplicit && ra.style == .plainDecimal {
            raUnitAssumed = true
            assumptions.append("Interpreted unlabeled decimal RA (>= 24) as degrees.")
        } else if !ra.unitIsExplicit && (ra.style == .colonSexagesimal || ra.style == .spaceSexagesimal) {
            raUnitAssumed = true
            assumptions.append("Interpreted unlabeled sexagesimal RA as hours (conventional HMS/DMS).")
            if ra.valueInDegrees == 0.0 && ra.isSigned && !ra.hasExplicitNegativeSign {
                warnings.append("Leading '+' on sexagesimal RA.")
            }
        }

        return .resolved(ParseCandidate(
            coordinate: finalCoord,
            format: format,
            raUnit: ra.unit,
            raSourceUnitAssumed: raUnitAssumed,
            frameEvidence: frameEvidence,
            warnings: warnings,
            assumptions: assumptions,
            sourceSpans: [span],
            label: "\(format.rawValue)"
        ))
    }
}
