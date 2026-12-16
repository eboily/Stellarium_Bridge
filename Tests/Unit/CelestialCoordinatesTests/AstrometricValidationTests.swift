import Foundation
import XCTest
@testable import CelestialCoordinates

final class AstrometricValidationTests: XCTestCase {
    private struct ReferenceFile: Decodable {
        struct Metadata: Decodable {
            let toleranceArcsec: Double
        }
        struct Row: Decodable {
            let id: String
            let inputRADeg: Double
            let inputDecDeg: Double
            let expectedRADeg: Double
            let expectedDecDeg: Double
            let inputVector: [Double]
            let expectedVector: [Double]
        }
        let metadata: Metadata
        let icrsToFk5J2000: [Row]
    }

    private func repositoryRoot() -> URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    func testCardinalDirectionsAndUnitVectorRoundTrip() throws {
        let cardinals: [(Double, Double, UnitVector3D)] = [
            (0.0, 0.0, UnitVector3D(x: 1, y: 0, z: 0)),
            (90.0, 0.0, UnitVector3D(x: 0, y: 1, z: 0)),
            (180.0, 0.0, UnitVector3D(x: -1, y: 0, z: 0)),
            (270.0, 0.0, UnitVector3D(x: 0, y: -1, z: 0)),
            (0.0, 90.0, UnitVector3D(x: 0, y: 0, z: 1)),
            (0.0, -90.0, UnitVector3D(x: 0, y: 0, z: -1)),
        ]
        for (ra, dec, expected) in cardinals {
            let coord = try EquatorialCoordinate(raDegrees: ra, decDegrees: dec, frame: .fk5J2000)
            let v = coord.unitVector
            XCTAssertEqual(v.norm, 1.0, accuracy: 1e-15)
            XCTAssertEqual(v.x, expected.x, accuracy: 1e-15)
            XCTAssertEqual(v.y, expected.y, accuracy: 1e-15)
            XCTAssertEqual(v.z, expected.z, accuracy: 1e-15)
            XCTAssertEqual(v.angularSeparationArcseconds(to: expected), 0.0, accuracy: 1e-10)
            let back = v.toEquatorialCoordinate(frame: .fk5J2000)
            XCTAssertEqual(back.decDegrees, dec, accuracy: 1e-12)
        }
    }

    func testICRSToFK5J2000ReferenceVectorsAndRoundTrip() throws {
        let url = repositoryRoot().appendingPathComponent("Tests/Fixtures/astrometric-reference-vectors.json")
        let data = try Data(contentsOf: url)
        let ref = try JSONDecoder().decode(ReferenceFile.self, from: data)
        let transformer = FrameTransformer()

        for row in ref.icrsToFk5J2000 {
            let icrsCoord = try EquatorialCoordinate(raDegrees: row.inputRADeg, decDegrees: row.inputDecDeg, frame: .icrs, frameIsAssumed: false)
            let fk5Coord = try transformer.transform(icrsCoord, to: .fk5J2000)
            let expectedVec = UnitVector3D(x: row.expectedVector[0], y: row.expectedVector[1], z: row.expectedVector[2])
            let sepArcsec = fk5Coord.unitVector.angularSeparationArcseconds(to: expectedVec)
            XCTAssertLessThan(sepArcsec, ref.metadata.toleranceArcsec, "Separation mismatch for \(row.id)")

            // Inverse transformation round-trip
            let backICRS = try transformer.transform(fk5Coord, to: .icrs)
            let roundTripSepArcsec = backICRS.unitVector.angularSeparationArcseconds(to: icrsCoord.unitVector)
            XCTAssertLessThan(roundTripSepArcsec, 1e-7, "Round-trip error too large for \(row.id)")
        }
    }

    func testUnsupportedFrameTransformationsFailExplicitly() throws {
        let transformer = FrameTransformer()
        let b1950 = try EquatorialCoordinate(raDegrees: 180.0, decDegrees: 30.0, frame: .fk4B1950, frameIsAssumed: false)
        let jnow = try EquatorialCoordinate(raDegrees: 180.0, decDegrees: 30.0, frame: .jNowMeanOfDate, frameIsAssumed: false)
        XCTAssertThrowsError(try transformer.transform(b1950, to: .fk5J2000))
        XCTAssertThrowsError(try transformer.transform(jnow, to: .fk5J2000))
    }

    func testSeededPropertyAndFuzzParserDeterminism() throws {
        struct SplitMix64 {
            var state: UInt64
            mutating func next() -> UInt64 {
                state &+= 0x9e3779b97f4a7c15
                var z = state
                z = (z ^ (z >> 30)) &* 0xbf58476d1ce4e5b9
                z = (z ^ (z >> 27)) &* 0x94d049bb133111eb
                return z ^ (z >> 31)
            }
            mutating func nextUnit() -> Double {
                Double(next() >> 11) / Double(1 << 53)
            }
        }

        var rng = SplitMix64(state: 0x5EED_2026_1216)
        let parser = CoordinateParser()

        // 1. 500 random valid coordinates round-tripping through HMS/DMS and decimal
        for _ in 0..<500 {
            let ra = rng.nextUnit() * 359.9999
            let dec = rng.nextUnit() * 180.0 - 90.0
            let coord = try EquatorialCoordinate(raDegrees: ra, decDegrees: dec, frame: .fk5J2000)

            let formattedSexagesimal = coord.formattedSexagesimalPair(raFractionDigits: 4, decFractionDigits: 4)
            let formattedDec = coord.formattedDecimalDegrees(fractionDigits: 8)

            let parsed1 = try parser.parse(formattedSexagesimal)
            let parsed2 = try parser.parse(formattedSexagesimal)
            XCTAssertEqual(parsed1, parsed2, "Parser must be deterministic")

            if case let .resolved(c) = parsed1 {
                let sep = c.coordinate.unitVector.angularSeparationArcseconds(to: coord.unitVector)
                XCTAssertLessThan(sep, 0.01, "Round-trip sexagesimal separation exceeded 10 mas")
            } else {
                XCTFail("Formatted sexagesimal pair must resolve unambiguously: \(formattedSexagesimal)")
            }

            var degOpts = ParseOptions()
            degOpts.unlabeledDecimalRAPolicy = .preferDegrees
            if case let .resolved(cDec) = try parser.parse(formattedDec, options: degOpts) {
                let sep = cDec.coordinate.unitVector.angularSeparationArcseconds(to: coord.unitVector)
                XCTAssertLessThan(sep, 1e-4)
            } else {
                XCTFail("Formatted decimal pair failed: \(formattedDec)")
            }
        }

        // 2. 500 random malformed/adversarial inputs: must never crash or hang
        let alphabet = Array("0123456789abcdefhdmns°′″'\":,;/-+={}[]\"\\ \n\tNaNInf")
        for _ in 0..<500 {
            let len = Int(rng.next() % 96)
            var fuzz = ""
            fuzz.reserveCapacity(len)
            for _ in 0..<len {
                fuzz.append(alphabet[Int(rng.next() % UInt64(alphabet.count))])
            }
            _ = try? parser.parse(fuzz)
        }
    }
}
