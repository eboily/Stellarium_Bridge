import Foundation
import CelestialCoordinates

/// Actor coordinating Stellarium navigation requests so older requests cannot supersede newer ones,
/// handling readiness polling, frame transformation to J2000, compound FOV changes, and pointing verification.
public actor StellariumNavigator {
    private let client: StellariumClient
    private let transformer = FrameTransformer()
    private var activeNavigationID: UInt64 = 0

    public init(client: StellariumClient) {
        self.client = client
    }

    /// Polls `GET /api/main/status` until Stellarium responds or `timeoutSeconds` elapses.
    public func waitUntilReady(
        timeoutSeconds: TimeInterval = 20.0,
        pollIntervalNanoseconds: UInt64 = 400_000_000
    ) async throws -> StellariumStatus {
        let deadline = Date().addingTimeInterval(timeoutSeconds)
        while true {
            try Task.checkCancellation()
            do {
                return try await client.getStatus()
            } catch let err as StellariumClientError {
                switch err {
                case .authenticationRequired, .authenticationFailed, .invalidEndpoint:
                    throw err
                default:
                    break
                }
            }
            if Date() >= deadline {
                throw StellariumClientError.readinessTimedOut(seconds: timeoutSeconds)
            }
            try await Task.sleep(nanoseconds: pollIntervalNanoseconds)
        }
    }

    /// Navigates Stellarium to `coordinate`, transforming to J2000 if needed, optionally adjusting FOV
    /// and verifying resulting pointing. Supersedes any older concurrent navigation request.
    public func navigate(
        to coordinate: EquatorialCoordinate,
        mode: MovementMode = .smoothFocus,
        fovDegrees: Double? = nil,
        verifyPointing: Bool = false,
        settleDelayNanoseconds: UInt64 = 1_200_000_000
    ) async throws -> NavigationResult {
        activeNavigationID &+= 1
        let myID = activeNavigationID

        let targetJ2000: EquatorialCoordinate
        do {
            targetJ2000 = try transformer.transform(coordinate, to: .fk5J2000)
        } catch let err as CoordinateError {
            throw StellariumClientError.unsupportedTransformation(err.localizedDescription)
        }

        let vector = targetJ2000.unitVector
        try Task.checkCancellation()
        guard myID == activeNavigationID else {
            throw CancellationError()
        }

        switch mode {
        case .smoothFocus:
            try await client.focusPosition(j2000Vector: vector)
        case .instantView:
            try await client.setViewDirection(j2000Vector: vector)
        }

        var fovApplied = false
        var partialError: StellariumClientError?

        if let fov = fovDegrees {
            guard myID == activeNavigationID else { throw CancellationError() }
            do {
                try await client.setFOV(degrees: fov)
                fovApplied = true
            } catch let err as StellariumClientError {
                partialError = err
            }
        }

        var verifiedCoord: EquatorialCoordinate?
        var angularErrorArcsec: Double?

        if verifyPointing && myID == activeNavigationID {
            if mode == .smoothFocus && settleDelayNanoseconds > 0 {
                try await Task.sleep(nanoseconds: settleDelayNanoseconds)
            }
            guard myID == activeNavigationID else { throw CancellationError() }
            do {
                let vectors = try await client.getView(coord: "j2000")
                if let actualVec = vectors.j2000 {
                    verifiedCoord = actualVec.toEquatorialCoordinate(frame: .fk5J2000, frameIsAssumed: false)
                    angularErrorArcsec = vector.angularSeparationArcseconds(to: actualVec)
                }
            } catch let err as StellariumClientError {
                if partialError == nil {
                    partialError = err
                }
            }
        }

        return NavigationResult(
            requestedJ2000: targetJ2000,
            movementApplied: true,
            fovApplied: fovApplied,
            partialError: partialError,
            verifiedJ2000: verifiedCoord,
            angularErrorArcseconds: angularErrorArcsec
        )
    }
}
