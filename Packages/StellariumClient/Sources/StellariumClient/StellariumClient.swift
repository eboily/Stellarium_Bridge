import Foundation
import CelestialCoordinates

/// Closure supplying an optional Remote Control password on demand without storing it inside requests or logs.
public typealias PasswordProvider = @Sendable () async -> String?

/// Asynchronous typed client for Stellarium Remote Control HTTP API v1.1.4.
public final class StellariumClient: Sendable {
    public let config: StellariumEndpointConfig
    private let transport: HTTPTransport
    private let passwordProvider: PasswordProvider?

    public init(
        config: StellariumEndpointConfig,
        transport: HTTPTransport = URLSessionHTTPTransport(),
        passwordProvider: PasswordProvider? = nil
    ) {
        self.config = config
        self.transport = transport
        self.passwordProvider = passwordProvider
    }

    // MARK: - Main Service

    public func getStatus() async throws -> StellariumStatus {
        let data = try await sendGET(path: "/api/main/status", retryIdempotent: true)
        do {
            return try JSONDecoder().decode(StellariumStatus.self, from: data)
        } catch {
            throw StellariumClientError.invalidResponse("Failed to decode /api/main/status JSON: \(error.localizedDescription)")
        }
    }

    public func getView(coord: String? = "j2000") async throws -> StellariumViewVectors {
        var query: [(String, String)] = []
        if let coord {
            query.append(("coord", coord))
        }
        let data = try await sendGET(path: "/api/main/view", query: query, retryIdempotent: true)
        return try StellariumViewVectors.decode(from: data)
    }

    public func clearSelection() async throws {
        _ = try await sendPOSTForm(path: "/api/main/focus", fields: [])
    }

    public func focusPosition(j2000Vector: UnitVector3D) async throws {
        let vecStr = j2000Vector.toJSONArrayString(precision: 15)
        _ = try await sendPOSTForm(path: "/api/main/focus", fields: [("position", vecStr)])
    }

    public func setViewDirection(j2000Vector: UnitVector3D) async throws {
        let vecStr = j2000Vector.toJSONArrayString(precision: 15)
        _ = try await sendPOSTForm(path: "/api/main/view", fields: [("j2000", vecStr)])
    }

    public func focusObject(name: String, mode: ObjectSelectionMode = .center) async throws {
        // Verify object exists first when centering/zooming via /api/objects/find or check status after
        let matches = try await findObjects(query: name)
        if matches.isEmpty {
            throw StellariumClientError.objectNotFound(name)
        }
        _ = try await sendPOSTForm(
            path: "/api/main/focus",
            fields: [("target", name), ("mode", mode.rawValue)]
        )
    }

    public func setFOV(degrees: Double) async throws {
        guard degrees.isFinite && degrees > 0.0 && degrees <= 235.0 else {
            throw StellariumClientError.invalidEndpoint("FOV \(degrees)° is outside supported range (0, 235].")
        }
        let fovStr = String(format: "%.6g", locale: Locale(identifier: "en_US_POSIX"), degrees)
        _ = try await sendPOSTForm(path: "/api/main/fov", fields: [("fov", fovStr)])
    }

    public func setTime(utcDate: Date, timerate: Double? = nil) async throws {
        let jd = JulianDate.from(date: utcDate)
        var fields: [(String, String)] = [
            ("time", String(format: "%.8f", locale: Locale(identifier: "en_US_POSIX"), jd))
        ]
        if let timerate {
            fields.append(("timerate", String(format: "%.12g", locale: Locale(identifier: "en_US_POSIX"), timerate)))
        }
        _ = try await sendPOSTForm(path: "/api/main/time", fields: fields)
    }

    // MARK: - Object & Location Services

    public func findObjects(query: String) async throws -> [String] {
        let data = try await sendGET(path: "/api/objects/find", query: [("str", query)], retryIdempotent: true)
        do {
            return try JSONDecoder().decode([String].self, from: data)
        } catch {
            throw StellariumClientError.invalidResponse("Failed to decode /api/objects/find array.")
        }
    }

    public func setLocation(
        latitudeDegrees: Double,
        longitudeDegrees: Double,
        altitudeMeters: Double? = nil,
        name: String? = nil,
        planet: String? = nil
    ) async throws {
        let posix = Locale(identifier: "en_US_POSIX")
        var fields: [(String, String)] = [
            ("latitude", String(format: "%.6f", locale: posix, latitudeDegrees)),
            ("longitude", String(format: "%.6f", locale: posix, longitudeDegrees))
        ]
        if let alt = altitudeMeters {
            fields.append(("altitude", String(format: "%.2f", locale: posix, alt)))
        }
        if let name {
            fields.append(("name", name))
        }
        if let planet {
            fields.append(("planet", planet))
        }
        _ = try await sendPOSTForm(path: "/api/location/setlocationfields", fields: fields)
    }

    // MARK: - HTTP Core

    private func sendGET(
        path: String,
        query: [(String, String)] = [],
        retryIdempotent: Bool
    ) async throws -> Data {
        var components = URLComponents(url: config.baseURL, resolvingAgainstBaseURL: false)!
        components.path = path
        if !query.isEmpty {
            components.queryItems = query.map { URLQueryItem(name: $0.0, value: $0.1) }
        }
        guard let url = components.url else {
            throw StellariumClientError.invalidEndpoint("Could not construct URL for \(path).")
        }

        let headers = await buildHeaders(contentType: nil)
        let req = HTTPRequest(
            method: "GET",
            url: url,
            headers: headers,
            body: nil,
            timeoutInterval: config.timeoutSeconds
        )

        let maxAttempts = retryIdempotent ? 2 : 1
        var lastError: Error?
        for attempt in 1...maxAttempts {
            try Task.checkCancellation()
            do {
                let response = try await transport.send(req)
                return try validateHTTPResponse(response, hadPassword: headers["Authorization"] != nil)
            } catch let err as StellariumClientError {
                lastError = err
                if case .timeout = err, attempt < maxAttempts {
                    try await Task.sleep(nanoseconds: 150_000_000)
                    continue
                }
                throw err
            }
        }
        throw lastError ?? StellariumClientError.transportFailure("Unknown GET failure.")
    }

    private func sendPOSTForm(
        path: String,
        fields: [(String, String)]
    ) async throws -> Data {
        var components = URLComponents(url: config.baseURL, resolvingAgainstBaseURL: false)!
        components.path = path
        guard let url = components.url else {
            throw StellariumClientError.invalidEndpoint("Could not construct URL for \(path).")
        }

        let encodedBody = fields
            .map { key, value in
                "\(formEncode(key))=\(formEncode(value))"
            }
            .joined(separator: "&")
            .data(using: .utf8) ?? Data()

        let headers = await buildHeaders(contentType: "application/x-www-form-urlencoded; charset=utf-8")
        let req = HTTPRequest(
            method: "POST",
            url: url,
            headers: headers,
            body: encodedBody,
            timeoutInterval: config.timeoutSeconds
        )
        // Never blindly replay POST commands with side effects.
        let response = try await transport.send(req)
        return try validateHTTPResponse(response, hadPassword: headers["Authorization"] != nil)
    }

    private func buildHeaders(contentType: String?) async -> [String: String] {
        var headers: [String: String] = [
            "Accept": "application/json, text/plain;q=0.9"
        ]
        if let contentType {
            headers["Content-Type"] = contentType
        }
        if let provider = passwordProvider, let password = await provider(), !password.isEmpty {
            let credentials = ":\(password)"
            if let data = credentials.data(using: .utf8) {
                headers["Authorization"] = "Basic \(data.base64EncodedString())"
            }
        }
        return headers
    }

    private func validateHTTPResponse(_ response: HTTPResponse, hadPassword: Bool) throws -> Data {
        switch response.statusCode {
        case 200...299:
            return response.body
        case 300...399:
            throw StellariumClientError.redirectBlocked(statusCode: response.statusCode)
        case 401:
            throw hadPassword ? StellariumClientError.authenticationFailed : StellariumClientError.authenticationRequired
        default:
            throw StellariumClientError.httpError(statusCode: response.statusCode, body: response.utf8String)
        }
    }

    private func formEncode(_ string: String) -> String {
        let hexDigits: [Character] = Array("0123456789ABCDEF")
        var out = ""
        out.reserveCapacity(string.utf8.count)
        for byte in string.utf8 {
            let isUnreserved = (byte >= 0x41 && byte <= 0x5A)
                || (byte >= 0x61 && byte <= 0x7A)
                || (byte >= 0x30 && byte <= 0x39)
                || byte == 0x2D || byte == 0x2E || byte == 0x5F || byte == 0x7E
            if isUnreserved {
                out.append(Character(UnicodeScalar(byte)))
            } else if byte == 0x20 {
                out.append("+")
            } else {
                out.append("%")
                out.append(hexDigits[Int(byte >> 4)])
                out.append(hexDigits[Int(byte & 0x0F)])
            }
        }
        return out
    }
}
