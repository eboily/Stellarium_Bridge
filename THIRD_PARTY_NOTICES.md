# Third-Party Notices

## Runtime Dependencies

**Stellarium Bridge** (`CelestialCoordinates`, `StellariumURI`, `StellariumClient`, `stellarium-bridge`, and `StellariumBridgeApp`) has **zero third-party runtime dependencies**. It builds exclusively against Apple system frameworks (`Foundation`, `SwiftUI`, `AppKit`, `Security`, `OSLog`, `ServiceManagement`, `Carbon`) on macOS and standard Swift/`FoundationNetworking` on Linux.

## External Interoperability & Reference Standards

- **Stellarium** (GNU General Public License v2 or later, <https://github.com/Stellarium/stellarium>): Stellarium Bridge communicates exclusively as an external client over Stellarium's documented Remote Control HTTP API and launches the user-installed Stellarium binary via macOS `NSWorkspace`. No Stellarium source code or GPL libraries are linked or redistributed.
- **IAU SOFA (`iauBi00` frame bias constants)**: The ICRS ↔ FK5 J2000 frame bias matrix uses the published IAU 2006 / SOFA `iauBi00` bias angles (`dα₀ = -0.0146″`, `ξ₀ = -0.0166170″`, `η₀ = -0.0068192″`), implemented cleanly from standard mathematical formulas without redistributing SOFA C source.
- **FITS WCS Standard** (Calabretta & Greisen 2002, NASA/GSFC): Referenced for `CTYPEi`, `CUNITi`, `RADESYS`, `EQUINOX`, and `CRVALi` keyword semantics.
- **IETF RFC 2119, RFC 3986, RFC 7595, RFC 8174**: Referenced for URI syntax, scheme registration considerations, and normative specification terminology.

## Development-Time Tools (Optional)

- `scripts/generate_astropy_oracle.py` can optionally be run with Python 3, `astropy`, and `pyerfa` to regenerate independent golden astrometric test vectors. Neither Python nor Astropy is required to build, test, or run Stellarium Bridge.
