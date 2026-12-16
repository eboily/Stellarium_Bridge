# Changelog

All notable changes to **Stellarium Bridge** will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [0.1.0] - 2026-12-16

### Added
- `CelestialCoordinates` cross-platform Swift library: deterministic coordinate parser supporting all 17 mandatory formats (decimal, explicit degrees, HMS/DMS letters/symbols, colon, SIMBAD, slash-separated, decimal hours, decimal minutes, named fields, JSON, CSV-escaped JSON, FITS WCS, free text, omitted seconds, inline frame tags), ambiguity detection, strict validation, rounding-carry formatters, 3D unit vectors, and IAU 2006 `iauBi00` ICRS ↔ FK5 J2000 frame bias transformation.
- `StellariumURI` cross-platform Swift library: RFC 3986-strict parser and canonical serializer for `stellarium://` and `stellarium-bridge://` links (`goto`, `object`, `launch`, `time`, `location`, `paste`), versioned conformance vectors (`docs/protocol/conformance-vectors.json`), and strict security validation.
- `StellariumClient` cross-platform Swift library: typed async client for Stellarium Remote Control API v1.1.4 with `URLSession` redirect blocking, HTTP Basic Auth, readiness polling, slew serialization, and partial-success reporting.
- `stellarium-bridge` CLI executable (`parse`, `uri`, `goto`, `object`, `status`, `launch`, `--stdin`, `--json`, `--dry-run`).
- `Stellarium Bridge.app` native macOS 14+ SwiftUI/AppKit menu-bar application with `NSPanel` Quick Go window, Carbon `RegisterEventHotKey` global shortcut (`⌘⇧G`), single-read Paste-and-Go with HUD feedback, Keychain credential storage, `SMAppService` launch-at-login, `NSApplicationDelegateAdaptor` Launch Services URL routing, per-command URI consent policies, local history, and scheme diagnostics.
- Packaging and CI workflows (`scripts/build-app.sh`, `scripts/package-release.sh`, `project.yml`, `.github/workflows/ci.yml`).
- Full documentation suite (`docs/research.md`, `docs/architecture.md`, `docs/coordinate-formats.md`, `docs/security.md`, `docs/testing.md`, `docs/user-guide.md`) and standalone upstream URI specification (`docs/protocol/stellarium-uri-proposal.md`, `docs/protocol/github-feature-request.md`).
