import Foundation
import XCTest
import CelestialCoordinates
@testable import StellariumURI

final class StellariumURIConformanceTests: XCTestCase {
    private let parser = StellariumURIParser()
    private let serializer = StellariumURISerializer()

    private struct ConformanceSuite: Decodable {
        struct ValidVector: Decodable {
            let id: String
            let uri: String
            let canonicalURI: String
            let command: String
            let scheme: String
            let version: Int
            let raDegrees: Double?
            let decDegrees: Double?
            let frame: String?
            let frameIsAssumed: Bool?
            let fovDegrees: Double?
            let label: String?
            let objectName: String?
            let focusMode: String?
            let utcTimestamp: String?
            let latitude: Double?
            let longitude: Double?
            let altitudeMeters: Double?
            let locationName: String?
        }

        struct InvalidVector: Decodable {
            let id: String
            let uri: String
            let expectedErrorCode: String
        }

        let validVectors: [ValidVector]
        let invalidVectors: [InvalidVector]
    }

    private func repositoryRoot() -> URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    func testAllConformanceVectorsFromJSON() throws {
        let url = repositoryRoot().appendingPathComponent("docs/protocol/conformance-vectors.json")
        let data = try Data(contentsOf: url)
        let suite = try JSONDecoder().decode(ConformanceSuite.self, from: data)

        for v in suite.validVectors {
            let cmd = try parser.parse(v.uri)
            XCTAssertEqual(cmd.commandName, v.command, "Command mismatch for \(v.id)")
            XCTAssertEqual(cmd.scheme.rawValue, v.scheme, "Scheme mismatch for \(v.id)")

            let includeVersionInCanonical = v.canonicalURI.contains("v=1")
            let reserialized = serializer.serialize(cmd, includeVersion: includeVersionInCanonical)
            XCTAssertEqual(reserialized, v.canonicalURI, "Canonical serialization mismatch for \(v.id)")

            // Round-trip re-parse must preserve semantics and canonical serialization must be idempotent
            let reparsed = try parser.parse(reserialized)
            XCTAssertEqual(serializer.serialize(reparsed, includeVersion: includeVersionInCanonical), reserialized, "Canonical serialization not idempotent for \(v.id)")
            if case let .goto(g1) = cmd, case let .goto(g2) = reparsed {
                XCTAssertEqual(g1.coordinate.raDegrees, g2.coordinate.raDegrees, accuracy: 1e-8)
                XCTAssertEqual(g1.coordinate.decDegrees, g2.coordinate.decDegrees, accuracy: 1e-8)
                XCTAssertEqual(g1.coordinate.frame, g2.coordinate.frame)
                XCTAssertEqual(g1.fovDegrees, g2.fovDegrees)
                XCTAssertEqual(g1.label, g2.label)
            } else {
                XCTAssertEqual(reparsed, cmd, "Round-trip parse mismatch for \(v.id)")
            }

            switch cmd {
            case let .goto(g):
                XCTAssertEqual(g.coordinate.raDegrees, v.raDegrees ?? -999, accuracy: 1e-10)
                XCTAssertEqual(g.coordinate.decDegrees, v.decDegrees ?? -999, accuracy: 1e-10)
                if let f = v.frame {
                    XCTAssertEqual(g.coordinate.frame.protocolIdentifier, f)
                }
                if let assumed = v.frameIsAssumed {
                    XCTAssertEqual(g.coordinate.frameIsAssumed, assumed)
                }
                if let fov = v.fovDegrees {
                    XCTAssertEqual(g.fovDegrees ?? -1, fov, accuracy: 1e-10)
                }
                XCTAssertEqual(g.label, v.label)
            case let .object(o):
                XCTAssertEqual(o.name, v.objectName)
                XCTAssertEqual(o.mode.rawValue, v.focusMode)
                if let fov = v.fovDegrees {
                    XCTAssertEqual(o.fovDegrees ?? -1, fov, accuracy: 1e-10)
                }
            case let .time(t):
                XCTAssertEqual(t.canonicalUTCTimestamp, v.utcTimestamp)
            case let .location(l):
                XCTAssertEqual(l.latitudeDegrees, v.latitude ?? -999, accuracy: 1e-10)
                XCTAssertEqual(l.longitudeDegrees, v.longitude ?? -999, accuracy: 1e-10)
                if let alt = v.altitudeMeters {
                    XCTAssertEqual(l.altitudeMeters ?? -999, alt, accuracy: 1e-6)
                }
                XCTAssertEqual(l.name, v.locationName)
            case .launch, .paste:
                break
            }
        }

        for inv in suite.invalidVectors {
            do {
                _ = try parser.parse(inv.uri)
                XCTFail("Expected invalid vector '\(inv.id)' to fail, but it succeeded")
            } catch let err as StellariumURIError {
                XCTAssertEqual(err.errorCode, inv.expectedErrorCode, "Error code mismatch for '\(inv.id)': got \(err.errorCode)")
            }
        }
    }

    func testOversizedURIAndControlCharactersRejected() {
        let longName = String(repeating: "A", count: 9_000)
        XCTAssertThrowsError(try parser.parse("stellarium://object/\(longName)")) { err in
            XCTAssertEqual((err as? StellariumURIError)?.errorCode, "input_too_large")
        }

        XCTAssertThrowsError(try parser.parse("stellarium://object/M31%0A")) { err in
            XCTAssertEqual((err as? StellariumURIError)?.errorCode, "invalid_parameter_value")
        }
    }
}
