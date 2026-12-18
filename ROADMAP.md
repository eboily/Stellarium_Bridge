# Roadmap — Stellarium Bridge

This roadmap outlines how **Stellarium Bridge** evolves from a single-tool macOS bridge for Stellarium Desktop into a general, tool-agnostic astronomical linking layer (`planetarium://`) while staying aligned with upstream Stellarium.

---

## Phase 1 — Stellarium Reference Bridge *(Completed — `v0.1.0`)*

- **Reusable Swift 6 Core Libraries (zero external dependencies):**
  - `CelestialCoordinates`: deterministic multi-format parser (decimal degrees, HMS/DMS letters & symbols, colon, SIMBAD, slash, decimal hours/minutes, named fields, JSON, CSV-escaped JSON, FITS WCS/amateur keywords, prose), ambiguity policies, strict validation, rounding-carry formatters, unit vectors, and IAU 2006 (`iauBi00`) ICRS ↔ FK5 J2000.0 frame bias.
  - `StellariumURI`: strict byte-level RFC 3986 parser and canonical serializer for `stellarium://` and `stellarium-bridge://` (`goto`, `object`, `launch`, `time`, `location`, `paste`).
  - `StellariumClient`: typed async client for Stellarium Remote Control API `1.1.4`, redirect blocking, HTTP Basic Auth, readiness polling, request superseding, and partial-success reporting.
- **Native macOS Application & CLI:**
  - Menu-bar app (`LSUIElement`), Quick Go floating panel with live clickable/copyable `stellarium://` URI preview, global Paste-and-Go (`⌘⇧G` via Carbon `RegisterEventHotKey`), startup URI protocol & examples window (`--help` CLI reference), Keychain credential storage, per-command URI consent policies, local history, and frontmost activation on `stellarium://` links.
  - `stellarium-bridge` CLI (`parse`, `uri`, `goto`, `object`, `status`, `launch`).
- **Specification & Packaging:**
  - Standalone **Draft / Proposed** `stellarium://` specification, conformance vectors, upstream GitHub Discussions proposal, and reproducible `.app` / `.zip` build scripts.

---

## Phase 2 — Astrometry, Hardening & Upstream Alignment

- **Upstream `stellarium://` Collaboration:**
  - Submit and iterate on the proposal in Stellarium GitHub Discussions (Ideas) ([github-feature-request.md](docs/protocol/github-feature-request.md)).
  - Align `conformance-vectors.json` with maintainer feedback (slew vs. instant behavior, `object/<name>` vs. `?name=...`, selection state, cross-platform single-instance IPC).
- **Extended Coordinate Frames & Scientific Oracle:**
  - Run `scripts/generate_astropy_oracle.py` in an Astropy/ERFA environment to cross-check and archive full golden reference fixtures.
  - Implement and oracle-verify `FK4 / B1950.0` (E-terms removal + precession) and explicit `JNow` (mean-of-date / true-of-date / apparent) transformations.
- **Live Verification & UX Polish:**
  - Execute `StellariumLiveIntegrationTests` against live Stellarium Desktop across poles, wraparound, and tracking states and record measured errors in [docs/testing.md](docs/testing.md).
  - Add dedicated UI flows for `time` / `location` URI confirmation details and minor UI refinements (e.g., non-grouped port display in Preferences).
- **Distribution & Signing:**
  - Produce universal (`arm64` + `x86_64`) release builds, Developer ID signing, Apple notarization, and DMG packaging outside restricted build sandboxes.

---

## Phase 3 — Multi-Tool Adapter Layer & `planetarium://`

Decouple the bridge from Stellarium so external documents and tools can link to a target-neutral sky position while each user chooses their preferred planetarium or sky viewer.

- **Backend Translation Abstraction (`PlanetariumBackend`):**
  - Define a pure Swift `PlanetariumBackend` protocol (`id`, `displayName`, `capabilities`, `probeStatus()`, `launch()`, `goto(_:)`, `focusObject(_:)`, `setFOV(_:)`).
  - Extract the existing `StellariumClient` / `StellariumNavigator` integration into `StellariumRemoteControlBackend` as the first adapter.
- **Provisional `planetarium://` URI Scheme:**
  - Register `planetarium://` alongside `stellarium://` and `stellarium-bridge://`, parsing into the same strict `SkyCommand` intermediate model.
  - Keep the portable `planetarium://` contract minimal (`goto` with J2000/ICRS decimal degrees + optional vertical `fov`, `object`, `launch`) and explicitly degrade or warn when a chosen backend lacks an optional capability (e.g., `fov`, `zoom` mode).
- **Direct Dispatch & Optional Native-URI Forwarding:**
  - Dispatch directly from the bridge to the active backend adapter by default (avoiding extra Launch Services hops).
  - Add an optional `NativeURIRedirectBackend` for target apps that ship their own native URI scheme, letting the bridge yield cleanly when Stellarium or another tool adds native support.
- **UI & CLI Backend Selection:**
  - Add a **Preferred Target App / Backend** picker in Preferences and a `--backend <id>` flag on `stellarium-bridge`.

---

## Phase 4 — Additional Planetarium & Virtual Observatory Backends

Validate the translation layer across heterogeneous protocols—no single target app needs to implement a new URI scheme to be supported:

1. **Web Sky Atlases (Zero-Setup Proof of Concept):**
   - `WebAtlasBackend` opening formatted `https://` deep links in the user's browser for **Stellarium Web**, **Aladin Lite**, **ESA Sky (ESASky)**, or **WorldWide Telescope**.
2. **Cartes du Ciel (Skychart):**
   - `CartesDuCielBackend` over Cartes du Ciel's local TCP/IP command socket (`SETRA`, `SETDEC`, `SETFOV`, `REDRAW`).
3. **IVOA SAMP Bridge (Aladin Desktop, TOPCAT, SAOImageDS9, AstroImageJ):**
   - `SAMPBridgeBackend` acting as an XML-RPC / Web Profile SAMP client sending `coord.pointAt.sky` (`ra`, `dec` in ICRS degrees) to connected Virtual Observatory desktop tools.
4. **Astrophotography & Planetarium Evaluators (Exploratory):**
   - Evaluate **KStars / Ekos** (D-Bus / CLI on Linux/macOS) and **N.I.N.A.** / **SkySafari** integrations where stable local APIs exist.

---

## Phase 5 — Ecosystem Reuse & Upstream Native Convergence

- **Versioned SwiftPM Distribution:** Tag semantic releases of `CelestialCoordinates`, `StellariumURI`, and `StellariumClient` for direct consumption in `AstroWorkbench` and companion Swift astronomy apps (macOS, iOS, iPadOS).
- **Upstream C++ / Qt Reference Contribution:** If Stellarium maintainers approve the `stellarium://` scope, contribute a clean `StelUriHandler` C++/Qt patch reusing `docs/protocol/conformance-vectors.json` directly in QtTest—requiring zero Remote Control dependency.
- **Cross-Platform Bridge Options:** Evaluate lightweight Linux (`.desktop` `x-scheme-handler/planetarium`) and Windows (`stellarium-bridge` CLI / protocol handler) wrappers sharing the core Swift parsing and protocol logic.

---

## Explicit Non-Goals

- **No arbitrary code execution from URIs:** Never allow `.ssc` scripting, shell commands, local file reads, or remote host/credential overrides via deep links.
- **No runtime LLMs, cloud services, or telemetry:** Parsing and routing remain 100% local and deterministic.
- **No replacing IVOA SAMP:** `planetarium://` and `stellarium://` target stateless clickable links in documents and browsers, complementing—not competing with—SAMP runtime messaging.
- **No unilateral scheme registration:** Do not file an IANA permanent/provisional registration for `stellarium://` without explicit Stellarium maintainer approval.
