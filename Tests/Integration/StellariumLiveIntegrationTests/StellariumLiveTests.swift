import Foundation
import XCTest
import CelestialCoordinates
@testable import StellariumClient

/// Gated live integration tests against a running Stellarium Desktop instance with Remote Control enabled.
/// Run with: `STELLARIUM_LIVE_TEST=1 swift test --filter StellariumLiveIntegrationTests`
final class StellariumLiveIntegrationTests: XCTestCase {
    private func makeLiveClient() throws -> StellariumClient {
        guard ProcessInfo.processInfo.environment["STELLARIUM_LIVE_TEST"] == "1" else {
            throw XCTSkip("Live Stellarium integration test skipped (set STELLARIUM_LIVE_TEST=1 to run against a running Stellarium instance).")
        }
        let host = ProcessInfo.processInfo.environment["STELLARIUM_HOST"] ?? "127.0.0.1"
        let port = Int(ProcessInfo.processInfo.environment["STELLARIUM_PORT"] ?? "8090") ?? 8090
        let password = ProcessInfo.processInfo.environment["STELLARIUM_PASSWORD"]
        let config = try StellariumEndpointConfig(host: host, port: port, timeoutSeconds: 5.0)
        return StellariumClient(config: config) { password }
    }

    func testLiveStatusAndCoordinateNavigationPointingAccuracy() async throws {
        let client = try makeLiveClient()
        let navigator = StellariumNavigator(client: client)

        let status = try await client.getStatus()
        XCTAssertNotNil(status.view?.fov)

        let positions: [(String, Double, Double)] = [
            ("Bubble Nebula (NGC 7635)", 350.20125, 61.2016666666667),
            ("Near North Pole", 15.0, 89.0),
            ("Negative Dec (M42)", 83.82208333333333, -5.391111111111111),
            ("RA Wrap Boundary", 359.9, -20.0)
        ]

        for (label, ra, dec) in positions {
            let coord = try EquatorialCoordinate(raDegrees: ra, decDegrees: dec, frame: .fk5J2000)
            let result = try await navigator.navigate(
                to: coord,
                mode: .instantView,
                fovDegrees: 5.0,
                verifyPointing: true,
                settleDelayNanoseconds: 300_000_000
            )
            XCTAssertTrue(result.fullySucceeded, "Navigation failed for \(label)")
            let errArcsec = try XCTUnwrap(result.angularErrorArcseconds, "Missing verified pointing for \(label)")
            print("[LIVE] \(label): angular error = \(errArcsec) arcsec")
            XCTAssertLessThan(errArcsec, 10.0, "Pointing error too large for \(label)")
        }

        // Object lookup + focus
        try await client.focusObject(name: "M31", mode: .center)
        try await client.clearSelection()
    }
}
