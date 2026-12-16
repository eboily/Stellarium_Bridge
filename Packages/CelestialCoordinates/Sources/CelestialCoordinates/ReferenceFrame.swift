import Foundation

/// Astronomical equatorial reference frame and equinox/epoch classification.
public enum ReferenceFrame: String, Sendable, Hashable, Codable, CaseIterable {
    /// International Celestial Reference System (barycentric, effectively epoch-independent).
    case icrs = "icrs"
    /// Fifth Fundamental Catalogue mean equator and equinox of J2000.0 (dynamical).
    case fk5J2000 = "j2000"
    /// Fourth Fundamental Catalogue mean equator and equinox of B1950.0.
    case fk4B1950 = "b1950"
    /// Mean equator and equinox of date.
    case jNowMeanOfDate = "jnow_mean"
    /// True equator and equinox of date (precession + nutation).
    case jNowTrueOfDate = "jnow_true"
    /// Apparent / topocentric equator and equinox of date.
    case jNowApparent = "jnow_apparent"

    /// Canonical lowercase protocol identifier where defined, or descriptive identifier.
    public var protocolIdentifier: String {
        rawValue
    }

    /// Human-readable frame label for UI and diagnostics.
    public var displayName: String {
        switch self {
        case .icrs:
            return "ICRS"
        case .fk5J2000:
            return "FK5 / J2000.0"
        case .fk4B1950:
            return "FK4 / B1950.0"
        case .jNowMeanOfDate:
            return "JNow (Mean of Date)"
        case .jNowTrueOfDate:
            return "JNow (True of Date)"
        case .jNowApparent:
            return "JNow (Apparent / Topocentric)"
        }
    }

    /// Parses common frame labels from free text, FITS `RADESYS`/`EQUINOX`, or URIs.
    /// Returns `nil` if unrecognized.
    public static func parseIdentifier(_ raw: String) -> ReferenceFrame? {
        let normalized = raw
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .replacingOccurrences(of: "_", with: "")
            .replacingOccurrences(of: "-", with: "")
            .replacingOccurrences(of: " ", with: "")
            .replacingOccurrences(of: "/", with: "")

        switch normalized {
        case "icrs":
            return .icrs
        case "j2000", "j2000.0", "fk5j2000", "fk5j2000.0", "fk5", "2000", "2000.0":
            return .fk5J2000
        case "b1950", "b1950.0", "fk4", "fk4b1950", "fk4b1950.0", "1950", "1950.0":
            return .fk4B1950
        case "jnow", "jnowmean", "meanofdate", "equinoxofdate":
            return .jNowMeanOfDate
        case "jnowtrue", "trueofdate":
            return .jNowTrueOfDate
        case "jnowapparent", "apparent", "topocentric":
            return .jNowApparent
        default:
            return nil
        }
    }
}

/// Deterministic astrometric frame transformation engine.
///
/// Implements exact identity transforms and the IAU 2006 / SOFA `iauBi00` frame bias
/// matrix between ICRS (GCRS) and FK5 / J2000.0. Transformations requiring precession,
/// nutation, E-terms of aberration, or observer time/location (`FK4/B1950`, `JNow` variants)
/// fail explicitly with `CoordinateError.unsupportedFrameTransformation` until backed by
/// independent astrometric oracle verification.
public struct FrameTransformer: Sendable {
    // IAU 2000/2006 (SOFA iauBi00) frame bias constants in arcseconds -> radians.
    // dAlpha0 = -0.0146", xi0 = -0.0166170", eta0 = -0.0068192"
    private static let arcsecToRad = Double.pi / (180.0 * 3600.0)
    private static let dAlpha0 = -0.0146 * arcsecToRad
    private static let xi0 = -0.0166170 * arcsecToRad
    private static let eta0 = -0.0068192 * arcsecToRad

    /// Exact orthogonal 3x3 frame bias matrix mapping ICRS (GCRS) unit vectors
    /// into FK5 / J2000.0 mean equator/equinox vectors:
    /// `B = R_x(-eta0) * R_y(xi0) * R_z(dAlpha0)` (SOFA passive frame-rotation convention).
    private static let icrsToJ2000Matrix: [[Double]] = {
        let rx = rotationX(-eta0)
        let ry = rotationY(xi0)
        let rz = rotationZ(dAlpha0)
        return multiply(rx, multiply(ry, rz))
    }()

    /// Inverse bias matrix mapping FK5 / J2000.0 vectors into ICRS: `B^T`.
    private static let j2000ToICRSMatrix: [[Double]] = transpose(icrsToJ2000Matrix)

    public init() {}

    /// Transforms an equatorial coordinate into `targetFrame`.
    public func transform(
        _ coordinate: EquatorialCoordinate,
        to targetFrame: ReferenceFrame
    ) throws -> EquatorialCoordinate {
        if coordinate.frame == targetFrame {
            return coordinate
        }

        switch (coordinate.frame, targetFrame) {
        case (.icrs, .fk5J2000):
            let v = UnitVector3D(coordinate: coordinate)
            let rotated = apply(Self.icrsToJ2000Matrix, to: v)
            return rotated.toEquatorialCoordinate(
                frame: .fk5J2000,
                frameIsAssumed: coordinate.frameIsAssumed
            )

        case (.fk5J2000, .icrs):
            let v = UnitVector3D(coordinate: coordinate)
            let rotated = apply(Self.j2000ToICRSMatrix, to: v)
            return rotated.toEquatorialCoordinate(
                frame: .icrs,
                frameIsAssumed: coordinate.frameIsAssumed
            )

        default:
            throw CoordinateError.unsupportedFrameTransformation(
                from: coordinate.frame,
                to: targetFrame
            )
        }
    }

    // SOFA-convention passive frame-rotation matrices.
    private static func rotationX(_ phi: Double) -> [[Double]] {
        let c = cos(phi)
        let s = sin(phi)
        return [
            [1.0, 0.0, 0.0],
            [0.0, c, s],
            [0.0, -s, c]
        ]
    }

    private static func rotationY(_ theta: Double) -> [[Double]] {
        let c = cos(theta)
        let s = sin(theta)
        return [
            [c, 0.0, -s],
            [0.0, 1.0, 0.0],
            [s, 0.0, c]
        ]
    }

    private static func rotationZ(_ psi: Double) -> [[Double]] {
        let c = cos(psi)
        let s = sin(psi)
        return [
            [c, s, 0.0],
            [-s, c, 0.0],
            [0.0, 0.0, 1.0]
        ]
    }

    private static func multiply(_ a: [[Double]], _ b: [[Double]]) -> [[Double]] {
        var result = Array(repeating: Array(repeating: 0.0, count: 3), count: 3)
        for i in 0..<3 {
            for j in 0..<3 {
                result[i][j] = a[i][0] * b[0][j] + a[i][1] * b[1][j] + a[i][2] * b[2][j]
            }
        }
        return result
    }

    private static func transpose(_ m: [[Double]]) -> [[Double]] {
        var result = Array(repeating: Array(repeating: 0.0, count: 3), count: 3)
        for i in 0..<3 {
            for j in 0..<3 {
                result[i][j] = m[j][i]
            }
        }
        return result
    }

    private func apply(_ m: [[Double]], to v: UnitVector3D) -> UnitVector3D {
        let nx = m[0][0] * v.x + m[0][1] * v.y + m[0][2] * v.z
        let ny = m[1][0] * v.x + m[1][1] * v.y + m[1][2] * v.z
        let nz = m[2][0] * v.x + m[2][1] * v.y + m[2][2] * v.z
        return UnitVector3D(unnormalizedX: nx, y: ny, z: nz)
    }
}
