# Architecture — Stellarium Bridge

## 1. Design Goals & Module Boundaries

Stellarium Bridge separates pure domain logic from macOS UI and application lifecycle so the core libraries are independently testable, Swift 6 concurrency-safe (`Sendable`), and reusable across macOS, iOS/iPadOS, Linux, CLI, and companion tools such as `AstroWorkbench`.

```text
+-------------------------------------------------------------------+
|               StellariumBridgeApp (macOS 14+ UI)                  |
|  MenuBarExtra · QuickGo NSPanel · Preferences · Carbon HotKey     |
|  NSApplicationDelegateAdaptor · Keychain · NSWorkspace · OSLog    |
+------------------------+-----------------------+------------------+
                         |                       |
                         v                       v
+------------------------+--+   +----------------+-----------------+
|      StellariumURI        |   |         StellariumClient         |
|  RFC 3986 strict parser   |   |  Typed Remote Control v1.1.4     |
|  Canonical serializer     |   |  Redirect-blocking URLSession    |
|  Protocol commands        |   |  StellariumNavigator actor       |
+------------+--------------+   +----------------+-----------------+
             |                                   |
             +-----------------+-----------------+
                               |
                               v
+-------------------------------------------------------------------+
|                       CelestialCoordinates                        |
|  Deterministic tokenizer/parser · Ambiguity & policy engine       |
|  Double-precision validation · UnitVector3D · IAU iauBi00 bias    |
+-------------------------------------------------------------------+
```

Also sharing all three core libraries is `stellarium-bridge` (`CLI/`), a scriptable command-line interface.

---

## 2. Core Libraries

### `CelestialCoordinates`
- **No AppKit/SwiftUI dependency.** Pure `Foundation`.
- **`EquatorialCoordinate`**: canonical `raDegrees ∈ [0, 360)`, `decDegrees ∈ [-90, +90]`, explicit `ReferenceFrame` + `frameIsAssumed`, and rounding-carry-safe HMS/DMS/decimal formatters using `en_US_POSIX`.
- **`UnitVector3D`**: right-handed Cartesian direction vector (`x = cos δ cos α`, `y = cos δ sin α`, `z = sin δ`) and numerically stable `atan2(||u × v||, u · v)` angular separation.
- **`FrameTransformer`**: exact identity transforms and IAU 2006 / SOFA `iauBi00` frame bias (`ICRS ↔ FK5 J2000.0`). Unsupported transforms (`FK4/B1950`, `JNow` variants) throw `CoordinateError.unsupportedFrameTransformation`.
- **`CoordinateParser` + `ScalarComponentParser` + `StructuredFormatParsers`**: bounded, deterministic parser returning `ParseOutcome` (`.resolved` or `.ambiguous`) with `Format`, `FrameEvidence`, `SourceSpan`, `warnings`, and `assumptions`.

### `StellariumURI`
- **No AppKit/SwiftUI dependency.** Depends only on `CelestialCoordinates`.
- **`StellariumURIParser`**: strict byte-level RFC 3986 scanner decoding `%XX` escapes once, preserving literal `+` in queries, rejecting duplicate keys, userinfo/ports/fragments, double-encoding, and unknown parameters, and bounding input length to 8,192 bytes.
- **`StellariumURISerializer`**: deterministic canonical URI generator using unreserved RFC 3986 encoding.

### `StellariumClient`
- **No AppKit/SwiftUI dependency.** Depends on `CelestialCoordinates`.
- **`HTTPTransport` / `URLSessionHTTPTransport`**: injectable transport abstraction; production transport blocks all HTTP `3xx` redirects via `URLSessionTaskDelegate` (`willPerformHTTPRedirection` → `nil`).
- **`StellariumClient`**: typed async interface to verified Stellarium Remote Control v1.1.4 endpoints (`/api/main/status`, `/api/main/view`, `/api/main/focus`, `/api/main/fov`, `/api/main/time`, `/api/objects/find`, `/api/location/setlocationfields`), supporting both string-encoded `"[x,y,z]"` and array `[x,y,z]` responses from `/api/main/view`, HTTP Basic Auth (`:<password>`), and no blind replay of side-effecting `POST` commands.
- **`StellariumNavigator` (`actor`)**: serializes navigation requests with monotonic sequence IDs so superseded requests cancel cleanly, polls readiness during Stellarium startup, transforms coordinates to J2000, applies optional FOV, and verifies final pointing while reporting partial success cleanly.

---

## 3. macOS Application (`StellariumBridgeApp`)

- **`BridgeAppModel` (`@MainActor`)**: coordinates Quick Go live parsing, ambiguity selection, single-read Paste-and-Go, external URI rate-limiting/coalescing and policy enforcement, launch-if-needed orchestration, and local history.
- **`BridgeAppDelegate` (`NSApplicationDelegateAdaptor`)**: handles `application(_:open:)` for reliable deep-link delivery across cold launch, warm launch, and `LSUIElement = true` menu-bar-only operation.
- **`FloatingPanelControllers`**: manages non-activating floating `NSPanel` windows (`QuickGoPanel`, transient `HUD`, `URIConfirmation`) alongside `PreferencesWindow` and `AboutWindow`.
- **`CarbonHotKeyService`**: registers global shortcut (`⌘⇧G` default) via Carbon `RegisterEventHotKey` so users never need to grant Accessibility or Input Monitoring permissions.

---

## 4. Key Design Decisions & Tradeoffs

1. **Direct Distribution Default vs. App Sandbox**: Launching an arbitrary user-selected `Stellarium.app`, Carbon global hotkeys, and arbitrary local-network HTTP ports work cleanly under direct Hardened Runtime distribution. Future Mac App Store sandboxing is documented via security-scoped bookmarks in [security.md](security.md).
2. **Zero External Dependencies**: Pure Apple SDK / Swift Standard Library avoids supply-chain exposure, enables offline deterministic builds, and keeps licensing strictly MIT-compatible.
3. **Custom Strict JSON & URI Scanners**: Swift's `JSONSerialization` silently overwrites duplicate keys and `URLComponents.queryItems` can mask duplicate keys or lax escaping; dedicated scanners catch duplicate keys, non-finite literals, malformed `%` escapes, and `+` ambiguity deterministically.
4. **Separate `smoothFocus` vs. `instantView`**: Exposed explicitly in Preferences so users can choose smooth slewing (`POST /api/main/focus`) or instantaneous centering (`POST /api/main/view`) with documented semantics.
