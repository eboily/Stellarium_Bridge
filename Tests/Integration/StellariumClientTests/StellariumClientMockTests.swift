import Foundation
import XCTest
import CelestialCoordinates
@testable import StellariumClient

final class MockHTTPTransport: HTTPTransport, @unchecked Sendable {
    typealias Handler = @Sendable (HTTPRequest) async throws -> HTTPResponse

    private let lock = NSLock()
    private var requests: [HTTPRequest] = []
    private let handler: Handler

    init(handler: @escaping Handler) {
        self.handler = handler
    }

    func send(_ request: HTTPRequest) async throws -> HTTPResponse {
        lock.withLock {
            requests.append(request)
        }
        return try await handler(request)
    }

    var recordedRequests: [HTTPRequest] {
        lock.withLock { requests }
    }
}

final class StellariumClientMockTests: XCTestCase {

    func testGotoFocusFOVAndPointingVerificationSequence() async throws {
        let coord = try EquatorialCoordinate(raDegrees: 350.20125, decDegrees: 61.2016666666667, frame: .fk5J2000)
        let expectedVec = coord.unitVector
        let vecString = expectedVec.toJSONArrayString(precision: 15)

        let transport = MockHTTPTransport { req in
            switch (req.method, req.url.path) {
            case ("POST", "/api/main/focus"):
                return HTTPResponse(statusCode: 200, body: Data("ok".utf8))
            case ("POST", "/api/main/fov"):
                return HTTPResponse(statusCode: 200, body: Data("ok".utf8))
            case ("GET", "/api/main/view"):
                let json = "{\"j2000\": \"\(vecString)\"}"
                return HTTPResponse(statusCode: 200, body: Data(json.utf8))
            default:
                XCTFail("Unexpected request: \(req.method) \(req.url)")
                return HTTPResponse(statusCode: 500, body: Data())
            }
        }

        let config = try StellariumEndpointConfig(host: "127.0.0.1", port: 8090)
        let client = StellariumClient(config: config, transport: transport) { "secret123" }
        let navigator = StellariumNavigator(client: client)

        let result = try await navigator.navigate(
            to: coord,
            mode: .smoothFocus,
            fovDegrees: 2.0,
            verifyPointing: true,
            settleDelayNanoseconds: 0
        )

        XCTAssertTrue(result.fullySucceeded)
        XCTAssertTrue(result.fovApplied)
        XCTAssertNotNil(result.angularErrorArcseconds)
        XCTAssertLessThan(result.angularErrorArcseconds ?? 999, 1e-6)

        let reqs = transport.recordedRequests
        XCTAssertEqual(reqs.count, 3)
        XCTAssertEqual(reqs[0].url.path, "/api/main/focus")
        XCTAssertEqual(reqs[1].url.path, "/api/main/fov")
        XCTAssertEqual(reqs[2].url.path, "/api/main/view")

        // Verify Basic Auth header uses empty username ":secret123"
        let expectedAuth = "Basic " + Data(":secret123".utf8).base64EncodedString()
        XCTAssertEqual(reqs[0].headers["Authorization"], expectedAuth)

        // Verify form encoding of position vector and fov
        let focusBody = String(data: reqs[0].body ?? Data(), encoding: .utf8) ?? ""
        XCTAssertTrue(focusBody.hasPrefix("position="))
        XCTAssertEqual(reqs[0].headers["Content-Type"], "application/x-www-form-urlencoded; charset=utf-8")

        let fovBody = String(data: reqs[1].body ?? Data(), encoding: .utf8) ?? ""
        XCTAssertEqual(fovBody, "fov=2")
    }

    func testPartialSuccessReportedWhenFocusSucceedsAndFOVFails() async throws {
        let transport = MockHTTPTransport { req in
            if req.url.path == "/api/main/focus" {
                return HTTPResponse(statusCode: 200, body: Data("ok".utf8))
            }
            return HTTPResponse(statusCode: 500, body: Data("fov failed".utf8))
        }
        let client = StellariumClient(config: try StellariumEndpointConfig(), transport: transport)
        let navigator = StellariumNavigator(client: client)
        let coord = try EquatorialCoordinate(raDegrees: 10.0, decDegrees: 20.0, frame: .fk5J2000)

        let result = try await navigator.navigate(to: coord, mode: .smoothFocus, fovDegrees: 5.0, verifyPointing: false)
        XCTAssertTrue(result.movementApplied)
        XCTAssertFalse(result.fovApplied)
        XCTAssertFalse(result.fullySucceeded)
        XCTAssertEqual(result.partialError, .httpError(statusCode: 500, body: "fov failed"))
    }

    func testErrorHandlingAuthRedirectTimeoutRefusedAndMalformedJSON() async throws {
        let coord = try EquatorialCoordinate(raDegrees: 10.0, decDegrees: 20.0, frame: .fk5J2000)

        // 401 without password -> authenticationRequired
        let unauthClient = StellariumClient(
            config: try StellariumEndpointConfig(),
            transport: MockHTTPTransport { _ in HTTPResponse(statusCode: 401, body: Data()) }
        )
        do {
            _ = try await unauthClient.getStatus()
            XCTFail()
        } catch let err as StellariumClientError {
            XCTAssertEqual(err, .authenticationRequired)
        }

        // 401 with password -> authenticationFailed
        let badAuthClient = StellariumClient(
            config: try StellariumEndpointConfig(),
            transport: MockHTTPTransport { _ in HTTPResponse(statusCode: 401, body: Data()) },
            passwordProvider: { "wrong" }
        )
        do {
            _ = try await badAuthClient.getStatus()
            XCTFail()
        } catch let err as StellariumClientError {
            XCTAssertEqual(err, .authenticationFailed)
        }

        // 302 redirect -> redirectBlocked
        let redirectClient = StellariumClient(
            config: try StellariumEndpointConfig(),
            transport: MockHTTPTransport { _ in HTTPResponse(statusCode: 302, body: Data()) }
        )
        do {
            _ = try await redirectClient.setViewDirection(j2000Vector: coord.unitVector)
            XCTFail()
        } catch let err as StellariumClientError {
            XCTAssertEqual(err, .redirectBlocked(statusCode: 302))
        }

        // Malformed status JSON -> invalidResponse
        let malformedClient = StellariumClient(
            config: try StellariumEndpointConfig(),
            transport: MockHTTPTransport { _ in HTTPResponse(statusCode: 200, body: Data("{bad json".utf8)) }
        )
        do {
            _ = try await malformedClient.getStatus()
            XCTFail()
        } catch let err as StellariumClientError {
            if case .invalidResponse = err {} else { XCTFail("Expected invalidResponse, got \(err)") }
        }

        // Connection refused -> no retry on POST
        let refusedTransport = MockHTTPTransport { _ in
            throw StellariumClientError.connectionRefused("Connection refused")
        }
        let refusedClient = StellariumClient(config: try StellariumEndpointConfig(), transport: refusedTransport)
        do {
            try await refusedClient.focusPosition(j2000Vector: coord.unitVector)
            XCTFail()
        } catch let err as StellariumClientError {
            XCTAssertEqual(err, .connectionRefused("Connection refused"))
        }
        XCTAssertEqual(refusedTransport.recordedRequests.count, 1)
    }

    func testDelayedReadinessPollingAndObjectNotFound() async throws {
        let attempts = NSLockWithCount()
        let transport = MockHTTPTransport { req in
            if req.url.path == "/api/main/status" {
                let n = attempts.increment()
                if n < 3 {
                    throw StellariumClientError.connectionRefused("Starting up")
                }
                return HTTPResponse(statusCode: 200, body: Data("{\"view\":{\"fov\":60.0}}".utf8))
            }
            if req.url.path == "/api/objects/find" {
                return HTTPResponse(statusCode: 200, body: Data("[]".utf8))
            }
            return HTTPResponse(statusCode: 200, body: Data())
        }
        let client = StellariumClient(config: try StellariumEndpointConfig(), transport: transport)
        let navigator = StellariumNavigator(client: client)

        let status = try await navigator.waitUntilReady(timeoutSeconds: 2.0, pollIntervalNanoseconds: 10_000_000)
        XCTAssertEqual(status.view?.fov, 60.0)
        XCTAssertEqual(attempts.value, 3)

        do {
            try await client.focusObject(name: "NONEXISTENT_OBJECT_XYZ")
            XCTFail()
        } catch let err as StellariumClientError {
            XCTAssertEqual(err, .objectNotFound("NONEXISTENT_OBJECT_XYZ"))
        }
    }

    func testJulianDateConversionAndConcurrentNavigationSuperseding() async throws {
        // J2000.0 = 2000-01-01T12:00:00Z = JD 2451545.0
        let j2000Date = ISO8601DateFormatter().date(from: "2000-01-01T12:00:00Z")!
        XCTAssertEqual(JulianDate.from(date: j2000Date), 2451545.0, accuracy: 1e-10)

        let targetDate = ISO8601DateFormatter().date(from: "2026-12-16T22:00:00Z")!
        // 2026-12-16T22:00:00Z is 9846.416666666666 days after J2000.0
        XCTAssertEqual(JulianDate.from(date: targetDate), 2461391.4166666665, accuracy: 1e-6)

        // Concurrent request superseding: slower first navigation yields to newer second navigation
        let transport = MockHTTPTransport { req in
            if req.url.path == "/api/main/focus" {
                let body = String(data: req.body ?? Data(), encoding: .utf8) ?? ""
                if body.contains("1%2C0%2C0") {
                    try await Task.sleep(nanoseconds: 150_000_000)
                }
            }
            return HTTPResponse(statusCode: 200, body: Data("ok".utf8))
        }
        let client = StellariumClient(config: try StellariumEndpointConfig(), transport: transport)
        let navigator = StellariumNavigator(client: client)

        let first = try EquatorialCoordinate(raDegrees: 0.0, decDegrees: 0.0, frame: .fk5J2000)
        let second = try EquatorialCoordinate(raDegrees: 90.0, decDegrees: 0.0, frame: .fk5J2000)

        async let nav1: NavigationResult? = try? await navigator.navigate(to: first, mode: .smoothFocus, fovDegrees: 10.0)
        try await Task.sleep(nanoseconds: 20_000_000)
        async let nav2: NavigationResult = try await navigator.navigate(to: second, mode: .smoothFocus, fovDegrees: 5.0)

        let r1 = await nav1
        let r2 = try await nav2
        XCTAssertNil(r1, "Older superseded navigation must cancel before applying FOV")
        XCTAssertTrue(r2.fullySucceeded)
        XCTAssertEqual(r2.requestedJ2000.raDegrees, 90.0, accuracy: 1e-10)
    }
}

private final class NSLockWithCount: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0
    func increment() -> Int {
        lock.withLock {
            count += 1
            return count
        }
    }
    var value: Int {
        lock.withLock { count }
    }
}
