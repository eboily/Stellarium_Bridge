import Foundation

/// 3D Cartesian direction vector matching Stellarium's equatorial vector convention:
/// `x = cos(dec) * cos(ra)`, `y = cos(dec) * sin(ra)`, `z = sin(dec)`.
public struct UnitVector3D: Sendable, Hashable, Codable {
    public let x: Double
    public let y: Double
    public let z: Double

    /// Creates a unit vector from raw Cartesian components, renormalizing if non-zero.
    public init(unnormalizedX x: Double, y: Double, z: Double) {
        let len = (x * x + y * y + z * z).squareRoot()
        if len > 0 && len.isFinite {
            self.x = x / len
            self.y = y / len
            self.z = z / len
        } else {
            self.x = x
            self.y = y
            self.z = z
        }
    }

    /// Creates a vector directly from components without rescaling (for exact fixture tests).
    public init(x: Double, y: Double, z: Double) {
        self.x = x
        self.y = y
        self.z = z
    }

    /// Converts an equatorial coordinate (RA/Dec in degrees) into a 3D unit vector.
    public init(coordinate: EquatorialCoordinate) {
        let alpha = coordinate.raDegrees * Double.pi / 180.0
        let delta = coordinate.decDegrees * Double.pi / 180.0
        let cosDelta = cos(delta)
        self.x = cosDelta * cos(alpha)
        self.y = cosDelta * sin(alpha)
        self.z = sin(delta)
    }

    /// Euclidean norm `sqrt(x^2 + y^2 + z^2)`.
    public var norm: Double {
        (x * x + y * y + z * z).squareRoot()
    }

    /// Converts back to spherical equatorial coordinates using numerically stable `atan2`.
    public func toEquatorialCoordinate(
        frame: ReferenceFrame = .fk5J2000,
        frameIsAssumed: Bool = false
    ) -> EquatorialCoordinate {
        let rho = hypot(x, y)
        let decRad = atan2(z, rho)
        var raRad = atan2(y, x)
        if raRad < 0 {
            raRad += 2.0 * Double.pi
        }
        var raDeg = raRad * 180.0 / Double.pi
        if raDeg >= 360.0 || raDeg == -0.0 {
            raDeg = 0.0
        }
        var decDeg = decRad * 180.0 / Double.pi
        if decDeg > 90.0 { decDeg = 90.0 }
        if decDeg < -90.0 { decDeg = -90.0 }
        if decDeg == 0.0 { decDeg = 0.0 }
        return EquatorialCoordinate(
            uncheckedRADegrees: raDeg,
            decDegrees: decDeg,
            frame: frame,
            frameIsAssumed: frameIsAssumed
        )
    }

    /// Numerically stable angular separation in radians using `atan2(||u x v||, u . v)`.
    public func angularSeparationRadians(to other: UnitVector3D) -> Double {
        let cx = y * other.z - z * other.y
        let cy = z * other.x - x * other.z
        let cz = x * other.y - y * other.x
        let crossNorm = (cx * cx + cy * cy + cz * cz).squareRoot()
        let dot = x * other.x + y * other.y + z * other.z
        return atan2(crossNorm, dot)
    }

    /// Numerically stable angular separation in degrees.
    public func angularSeparationDegrees(to other: UnitVector3D) -> Double {
        angularSeparationRadians(to: other) * 180.0 / Double.pi
    }

    /// Numerically stable angular separation in arcseconds.
    public func angularSeparationArcseconds(to other: UnitVector3D) -> Double {
        angularSeparationDegrees(to: other) * 3600.0
    }

    /// Formats as a compact JSON array string `"[x,y,z]"` using POSIX decimal formatting.
    public func toJSONArrayString(precision: Int = 15) -> String {
        let fmt = "%.\(precision)g"
        let sx = String(format: fmt, locale: Locale(identifier: "en_US_POSIX"), x)
        let sy = String(format: fmt, locale: Locale(identifier: "en_US_POSIX"), y)
        let sz = String(format: fmt, locale: Locale(identifier: "en_US_POSIX"), z)
        return "[\(sx),\(sy),\(sz)]"
    }
}
