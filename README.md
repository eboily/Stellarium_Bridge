# Stellarium Bridge

A native macOS menu-bar utility, CLI tool, and reusable Swift package suite that lets you copy or paste any equatorial celestial coordinate format—or click `stellarium://` deep links—and immediately center **Stellarium Desktop** via its Remote Control HTTP API.

Includes a separate, platform-independent **Draft / Proposed** specification (`stellarium://`) for upstream Stellarium maintainer review.

---

## Features

- **Single-Field Quick Go & Global Paste-and-Go (`⌘⇧G`):** Paste decimal degrees, HMS/DMS (letters or Unicode symbols), colon/SIMBAD/slash formats, decimal hours/minutes, `RA=... DEC=...`, JSON, CSV-escaped JSON, FITS WCS (`CRVAL1`/`CRVAL2`), or labeled prose—never split RA and Dec manually.
- **Scientific & Ambiguity Discipline:** Distinguishes syntax from reference frame (`ICRS` ↔ `FK5 J2000.0` via IAU 2006 `iauBi00` frame bias), flags assumed frames, preserves negative-zero declination (`-00°30′00″ = -0.5°`), and refuses to guess silently on ambiguous unlabeled RA (`12.5, 45.3`).
- **Provisional `stellarium://` & `stellarium-bridge://` Deep Links:** Strict RFC 3986 validation (`goto`, `object`, `launch`, plus confirmation-gated `time`, `location`, and `paste`), burst rate-limiting, and Launch Services routing via `NSApplicationDelegate`.
- **Reusable Zero-Dependency Swift Libraries:** `CelestialCoordinates`, `StellariumURI`, and `StellariumClient` (no SwiftUI/AppKit dependencies; ready for macOS, iOS/iPadOS, Linux, and `AstroWorkbench`).
- **Scriptable CLI (`stellarium-bridge`):** `parse`, `uri`, `goto`, `object`, `status`, and `launch` with `--json`, `--stdin`, and `--dry-run`.

---

## Screenshots

| Quick Go | Menu Bar |
|---|---|
| <img src="docs/QuickGo.jpg" alt="Quick Go floating panel showing live coordinate parsing and clickable stellarium:// URI" width="460" /> | <img src="docs/BarItemMenu.jpg" alt="Stellarium Bridge menu bar dropdown" width="320" /> |

### Preferences

| Connection & Installation | Coordinate Defaults & Motion |
|---|---|
| <img src="docs/Preferences_1.jpg" alt="Preferences: Connection and Stellarium Installation" width="420" /> | <img src="docs/Preferences_2.jpg" alt="Preferences: Coordinate Defaults and Motion" width="420" /> |

| Shortcuts & History | Links & Security |
|---|---|
| <img src="docs/Preferences_3.jpg" alt="Preferences: Shortcuts and History" width="420" /> | <img src="docs/Preferences_4.jpg" alt="Preferences: Links, URI Policies, and Scheme Registration Diagnostics" width="420" /> |

---

## Prerequisites & Compatibility

| Component | Verified Version / Requirement |
|---|---|
| Operating System | macOS 14.0+ (Apple Silicon / Universal); core libraries also build on iOS 17+ and Linux |
| Toolchain | Swift 6.0+ / Xcode 16+ (verified on Swift 6.4.2 / Xcode 27.2 / macOS 27.2.1) |
| Stellarium Desktop | Verified against Stellarium `26.3.0` (`RemoteControl` OpenAPI `1.1.4`); compatible with Stellarium versions exposing `/api/main/*`, `/api/objects/find`, `/api/location/setlocationfields` |

---

## Quick Start

### 1. Enable Stellarium Remote Control
1. Open **Stellarium Desktop** → **Configuration** (`F2` / `⌘,`) → **Plugins** → **Remote Control**.
2. Enable **Load at startup**, open **Configure**, ensure **Server enabled** is checked on port `8090` (default `127.0.0.1:8090`), and restart Stellarium.

### 2. Build & Run Tests
```bash
swift test
```
*(In restricted sandboxes where `~/Library` caches are read-only, use `HOME=/tmp/swift-home TMPDIR=/tmp CLANG_MODULE_CACHE_PATH=/tmp/clang-cache swift test --disable-sandbox`.)*

### 3. Build & Package the macOS `.app`
```bash
./scripts/build-app.sh
# Or build + create ZIP/DMG release archive:
./scripts/package-release.sh
```
This outputs `dist/Stellarium Bridge.app` (ad-hoc signed unless `CODESIGN_IDENTITY` is set; not Apple-notarized). Move `Stellarium Bridge.app` to `/Applications` and launch it once to register `stellarium://` and `stellarium-bridge://` with macOS Launch Services.
```bash
cp -R "dist/Stellarium Bridge.app" /Applications/
open "/Applications/Stellarium Bridge.app"
````


### 4. CLI Usage
```bash
swift run stellarium-bridge parse '02h 20m 30s, +57◦ 08’' --json
swift run stellarium-bridge uri '23:20:48.3 +61:12:06'
swift run stellarium-bridge goto '350.20125, 61.201667' --fov 2 --dry-run
swift run stellarium-bridge object 'M31' --mode zoom
swift run stellarium-bridge status
pbpaste | swift run stellarium-bridge goto --stdin
```

### 5. Deep Link Examples
```bash
open 'stellarium://goto?ra=350.20125&dec=61.201667&fov=2'
open 'stellarium://object/NGC7635?mode=zoom'
open 'stellarium://object/C%2F2023%20A3'
open 'stellarium://launch'
```

---

## Repository Layout

- [`Packages/CelestialCoordinates`](Packages/CelestialCoordinates/Sources/CelestialCoordinates) — Parser, validator, unit vectors, IAU `iauBi00` frame bias
- [`Packages/StellariumURI`](Packages/StellariumURI/Sources/StellariumURI) — RFC 3986 URI parser and canonical serializer
- [`Packages/StellariumClient`](Packages/StellariumClient/Sources/StellariumClient) — Typed Remote Control HTTP client & `StellariumNavigator` actor
- [`CLI`](CLI/Sources/StellariumBridgeCLI) — `stellarium-bridge` CLI
- [`App`](App/Sources/StellariumBridgeApp) — Native macOS SwiftUI + AppKit menu-bar application
- [`Tests`](Tests) — Unit, mock-HTTP integration, gated live-Stellarium, app-model tests, and fixtures
- [`docs/protocol/stellarium-uri-proposal.md`](docs/protocol/stellarium-uri-proposal.md) — Formal **Draft / Proposed** upstream URI specification

---

## Documentation

- [Research & Stellarium API Verification](docs/research.md)
- [Architecture](docs/architecture.md)
- [Coordinate Grammars, Frames & Precision](docs/coordinate-formats.md)
- [Security & Privacy Model](docs/security.md)
- [User Guide](docs/user-guide.md)
- [Testing & Verification Report](docs/testing.md)
- [Upstream `stellarium://` Proposal (Draft / Proposed)](docs/protocol/stellarium-uri-proposal.md)
- [Upstream GitHub Feature Request Draft](docs/protocol/github-feature-request.md)

## License

Recommended permissive open-source license: **MIT** ([LICENSE](LICENSE)), pending repository owner confirmation. See [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
