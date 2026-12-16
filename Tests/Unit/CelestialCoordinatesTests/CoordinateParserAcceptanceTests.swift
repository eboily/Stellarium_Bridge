import Foundation
import XCTest
@testable import CelestialCoordinates

final class CoordinateParserAcceptanceTests: XCTestCase {
    private let parser = CoordinateParser()

    private struct VectorFile: Decodable {
        let toleranceDegrees: Double
        let vectors: [VectorRow]
    }

    private struct VectorRow: Decodable {
        let id: String
        let format: String
        let input: String
        let expectedRADeg: Double
        let expectedDecDeg: Double
        let expectedFrame: String
        let frameIsAssumed: Bool
    }

    private func repositoryRoot() -> URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent() // CelestialCoordinatesTests
            .deletingLastPathComponent() // Unit
            .deletingLastPathComponent() // Tests
            .deletingLastPathComponent() // repo root
    }

    func testAllMandatorySection51VectorsFromFixture() throws {
        let fixtureURL = repositoryRoot().appendingPathComponent("Tests/Fixtures/coordinate-vectors.json")
        let data = try Data(contentsOf: fixtureURL)
        let decoded = try JSONDecoder().decode(VectorFile.self, from: data)
        XCTAssertEqual(decoded.vectors.count, 17)

        for row in decoded.vectors {
            let outcome = try parser.parse(row.input)
            guard case let .resolved(candidate) = outcome else {
                XCTFail("Expected resolved outcome for vector '\(row.id)' (\(row.input)), got ambiguous")
                continue
            }
            XCTAssertEqual(candidate.format.rawValue, row.format, "Format mismatch for '\(row.id)'")
            XCTAssertEqual(candidate.coordinate.raDegrees, row.expectedRADeg, accuracy: decoded.toleranceDegrees, "RA mismatch for '\(row.id)'")
            XCTAssertEqual(candidate.coordinate.decDegrees, row.expectedDecDeg, accuracy: decoded.toleranceDegrees, "Dec mismatch for '\(row.id)'")
            XCTAssertEqual(candidate.coordinate.frame.rawValue, row.expectedFrame, "Frame mismatch for '\(row.id)'")
            XCTAssertEqual(candidate.coordinate.frameIsAssumed, row.frameIsAssumed, "frameIsAssumed mismatch for '\(row.id)'")

            if row.id == "fits_wcs_crval_pair" {
                XCTAssertFalse(candidate.warnings.isEmpty, "Bare CRVAL pair must emit conditional WCS warning")
            }
            if row.id.hasPrefix("inline_frame") {
                XCTAssertEqual(candidate.frameEvidence, .explicitInlineTag)
            }
        }
    }

    func testUnicodeSubstitutionsAndWhitespace() throws {
        let inputs = [
            "23h\u{00A0}20m\u{00A0}48.3s\t+61º\u{2009}12’\u{2009}06”",
            "23h20m48.3s\n−00°30′00″",
            "02h 20m 30s, +57◦ 08’"
        ]
        if case let .resolved(c1) = try parser.parse(inputs[0]) {
            XCTAssertEqual(c1.coordinate.raDegrees, 350.20125, accuracy: 1e-10)
            XCTAssertEqual(c1.coordinate.decDegrees, 61.2016666666667, accuracy: 1e-10)
        } else { XCTFail("Expected resolved") }

        if case let .resolved(c2) = try parser.parse(inputs[1]) {
            XCTAssertEqual(c2.coordinate.raDegrees, 350.20125, accuracy: 1e-10)
            XCTAssertEqual(c2.coordinate.decDegrees, -0.5, accuracy: 1e-10)
        } else { XCTFail("Expected resolved") }

        if case let .resolved(c3) = try parser.parse(inputs[2]) {
            XCTAssertEqual(c3.coordinate.raDegrees, 35.125, accuracy: 1e-10)
            XCTAssertEqual(c3.coordinate.decDegrees, 57.1333333333333, accuracy: 1e-10)
        } else { XCTFail("Expected resolved") }
    }

    func testNegativeZeroDeclinationAndSignedFormatting() throws {
        let cases = [
            "10h 00m 00s -00° 30′ 00″",
            "10:00:00 -00:30:00",
            "10h 00m 00s −00d30m00s"
        ]
        for input in cases {
            guard case let .resolved(c) = try parser.parse(input) else {
                XCTFail("Expected resolved for \(input)")
                continue
            }
            XCTAssertEqual(c.coordinate.raDegrees, 150.0, accuracy: 1e-10)
            XCTAssertEqual(c.coordinate.decDegrees, -0.5, accuracy: 1e-10)
            XCTAssertEqual(c.coordinate.formattedDMS(fractionDigits: 1), "-00°30′00.0″")
        }
    }

    func testBoundariesPolesWraparoundAndRoundingCarry() throws {
        // Exact 360 and 24h wrap to 0
        if case let .resolved(c) = try parser.parse("360.0, +90.0") {
            XCTAssertEqual(c.coordinate.raDegrees, 0.0, accuracy: 1e-12)
            XCTAssertEqual(c.coordinate.decDegrees, 90.0, accuracy: 1e-12)
        } else { XCTFail() }

        if case let .resolved(c) = try parser.parse("24h00m00s -90°00′00″") {
            XCTAssertEqual(c.coordinate.raDegrees, 0.0, accuracy: 1e-12)
            XCTAssertEqual(c.coordinate.decDegrees, -90.0, accuracy: 1e-12)
        } else { XCTFail() }

        // Rounding carry in HMS & DMS formatters
        let carryRA = try EquatorialCoordinate(raDegrees: (23.0 + 59.0 / 60.0 + 59.99999 / 3600.0) * 15.0, decDegrees: 89.0 + 59.0 / 60.0 + 59.999 / 3600.0)
        XCTAssertEqual(carryRA.formattedHMS(fractionDigits: 2), "00h00m00.00s")
        XCTAssertEqual(carryRA.formattedDMS(fractionDigits: 1), "+90°00′00.0″")

        // Strict upper bound rejection when wrapExactUpperBound == false
        var noWrapOpts = ParseOptions()
        noWrapOpts.wrapExactUpperBound = false
        XCTAssertThrowsError(try parser.parse("360.0, 0.0", options: noWrapOpts))
    }

    func testInvalidInputsAndBounds() {
        let invalidInputs: [String] = [
            "",
            "   \n\t  ",
            "NaN, 10.0",
            "10.0, Infinity",
            "-1.0, 10.0",
            "360.1, 10.0",
            "100.0, 90.0001",
            "100.0, -90.0001",
            "23h60m00s +10°00′00″",
            "23h59m60s +10°00′00″",
            "23h00m00s +90°00′01″",
            "23.5h 20m +10°",
            "2MASS J23204830+6112060",
            "J232048.3+611206",
            "Galactic l=120.0 b=+30.0",
            "{\"ra\": 10, \"RA\": 20, \"dec\": 30}",
            "{\"ra\": NaN, \"dec\": 10}",
            "[10, 20]",
            "RA=10 RA=20 DEC=30",
            "\"{\"\"ra\"\":10,\"dec\":20}\"" // invalid CSV quote escaping
        ]
        for bad in invalidInputs {
            XCTAssertThrowsError(try parser.parse(bad), "Expected failure for invalid input: \(bad)")
        }
    }

    func testAmbiguityPoliciesForUnlabeledDecimalRA() throws {
        // 12.5, 45.3 is ambiguous under default policy
        let outcome = try parser.parse("12.5, 45.3")
        guard case let .ambiguous(reason, candidates, _) = outcome else {
            return XCTFail("Expected ambiguous outcome")
        }
        XCTAssertEqual(reason, .unlabeledDecimalRA)
        XCTAssertEqual(candidates.count, 2)
        XCTAssertEqual(candidates[0].coordinate.raDegrees, 12.5, accuracy: 1e-10)
        XCTAssertEqual(candidates[1].coordinate.raDegrees, 187.5, accuracy: 1e-10)

        var degOpts = ParseOptions()
        degOpts.unlabeledDecimalRAPolicy = .preferDegrees
        if case let .resolved(c) = try parser.parse("12.5, 45.3", options: degOpts) {
            XCTAssertEqual(c.coordinate.raDegrees, 12.5, accuracy: 1e-10)
        } else { XCTFail() }

        var hrOpts = ParseOptions()
        hrOpts.unlabeledDecimalRAPolicy = .preferHours
        if case let .resolved(c) = try parser.parse("12.5, 45.3", options: hrOpts) {
            XCTAssertEqual(c.coordinate.raDegrees, 187.5, accuracy: 1e-10)
        } else { XCTFail() }

        // Explicit degree sexagesimal RA must NEVER be treated as hours!
        if case let .resolved(c) = try parser.parse("12°30′00″ +45°18′00″") {
            XCTAssertEqual(c.coordinate.raDegrees, 12.5, accuracy: 1e-10)
            XCTAssertEqual(c.raUnit, .degrees)
        } else { XCTFail() }
    }

    func testFITSWCSFullReversedUnitsAlternateAndErrors() throws {
        // Reversed axes + radians + inline comments + ICRS
        let fitsReversed = """
        CTYPE1  = 'DEC--TAN'           / Declination first
        CTYPE2  = 'RA---TAN'           / Right Ascension second
        CUNIT1  = 'deg     '
        CUNIT2  = 'rad     '
        CRVAL1  = 1.0471975511965976D+01 / 10.47... deg
        CRVAL2  = 1.5707963267948966E+00 / pi/2 rad = 90 deg
        RADESYS = 'ICRS    '
        """
        if case let .resolved(c) = try parser.parse(fitsReversed) {
            XCTAssertEqual(c.coordinate.raDegrees, 90.0, accuracy: 1e-9)
            XCTAssertEqual(c.coordinate.decDegrees, 10.471975511965976, accuracy: 1e-9)
            XCTAssertEqual(c.coordinate.frame, .icrs)
            XCTAssertFalse(c.coordinate.frameIsAssumed)
        } else { XCTFail("Expected resolved reversed FITS WCS") }

        // Alternate WCS ambiguity
        let fitsAlt = """
        CTYPE1 = 'RA---TAN'
        CTYPE2 = 'DEC--TAN'
        CRVAL1 = 100.0
        CRVAL2 = 20.0
        CTYPE1A = 'RA---TAN'
        CTYPE2A = 'DEC--TAN'
        CRVAL1A = 100.5
        CRVAL2A = 20.5
        """
        if case let .ambiguous(reason, cands, _) = try parser.parse(fitsAlt) {
            XCTAssertEqual(reason, .alternateFITSWorldCoordinateSystems)
            XCTAssertEqual(cands.count, 2)
        } else { XCTFail("Expected alternate WCS ambiguity") }

        // Non-equatorial FITS axes must fail
        let fitsGalactic = """
        CTYPE1 = 'GLON-TAN'
        CTYPE2 = 'GLAT-TAN'
        CRVAL1 = 120.0
        CRVAL2 = 10.0
        """
        XCTAssertThrowsError(try parser.parse(fitsGalactic))
    }

    func testDecimalCommaAndProseFiltering() throws {
        if case let .resolved(c) = try parser.parse("350,20125; +61,201667") {
            XCTAssertEqual(c.coordinate.raDegrees, 350.20125, accuracy: 1e-10)
            XCTAssertEqual(c.coordinate.decDegrees, 61.201667, accuracy: 1e-10)
        } else { XCTFail() }

        let prose = "Observed on 2026-12-16 at 22:00:00 UTC (2MASS J23204830+6112060): RA 23h20m48.3s and Dec +61°12′06″, distance 2.5 kpc."
        if case let .resolved(c) = try parser.parse(prose) {
            XCTAssertEqual(c.coordinate.raDegrees, 350.20125, accuracy: 1e-10)
            XCTAssertEqual(c.coordinate.decDegrees, 61.2016666666667, accuracy: 1e-10)
        } else { XCTFail("Expected single extracted pair from prose") }

        let twoSources = "Source A at RA 10h00m00s, Dec +10°00′00″ and Source B at RA 11h00m00s, Dec +20°00′00″."
        if case let .ambiguous(reason, cands, _) = try parser.parse(twoSources) {
            XCTAssertEqual(reason, .multipleCoordinatePairs)
            XCTAssertEqual(cands.count, 2)
        } else { XCTFail("Expected ambiguity for two prose pairs") }
    }

    func testMixedUnitsAndJSONOrdering() throws {
        if case let .resolved(c) = try parser.parse("23h20m48.3s +61.201667°") {
            XCTAssertEqual(c.coordinate.raDegrees, 350.20125, accuracy: 1e-10)
            XCTAssertEqual(c.coordinate.decDegrees, 61.201667, accuracy: 1e-10)
        } else { XCTFail() }

        if case let .resolved(c) = try parser.parse("{\"dec\": -5.391111, \"ra\": 83.822083, \"frame\": \"ICRS\"}") {
            XCTAssertEqual(c.coordinate.raDegrees, 83.822083, accuracy: 1e-10)
            XCTAssertEqual(c.coordinate.decDegrees, -5.391111, accuracy: 1e-10)
            XCTAssertEqual(c.coordinate.frame, .icrs)
            XCTAssertFalse(c.coordinate.frameIsAssumed)
        } else { XCTFail() }
    }
}
