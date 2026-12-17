# Feature Request: Native `stellarium://` Custom URI Scheme Support for Stellarium Desktop

> **Note:** Draft prepared for upstream review on `Stellarium/stellarium` Issues or Discussions. Not yet posted.

## Problem Statement

When working across Stellarium Desktop, observing logs (Markdown/HTML), FITS viewers, SIMBAD, and astronomical papers, users must manually copy and split RA/Dec coordinates or type object names into Stellarium's Search dialog. While Stellarium Desktop has an excellent Remote Control HTTP plugin and `.ssc` script associations, it currently lacks a native desktop URI scheme (`stellarium://`) for one-click deep links from external documents and tools.

## Proposed User Workflow

Clicking or invoking a link such as:
- `stellarium://goto?ra=350.20125&dec=61.201667&frame=j2000&fov=2`
- `stellarium://object/M31`
- `stellarium://object/NGC7635?mode=zoom`
- `stellarium://object/C%2F2023%20A3`
- `stellarium://launch`

launches Stellarium Desktop (or forwards to the running instance) and centers the sky view on the requested J2000/ICRS position or catalog object without requiring users to enable an HTTP server or write `.ssc` scripts.

## Minimal Proposed v1 Scope

Keep the portable baseline intentionally small and deterministic:
1. `stellarium://goto?ra=<deg>&dec=<deg>[&frame=j2000|icrs][&fov=<deg>][&name=<label>]`
2. `stellarium://object/<percent-encoded-name>[?mode=center|zoom|mark&fov=<deg>]` (also accepting `?name=...`)
3. `stellarium://launch`

Canonical `goto` uses decimal degrees (`ra ∈ [0, 360)`, `dec ∈ [-90, 90]`) with fixed `j2000` default frame semantics and explicit vertical `fov` in degrees, independent of locale or user preferences.

## Security & Compatibility Considerations

- Strict allowlist of commands and parameters; no arbitrary `.ssc` scripting, shell execution, file access, or network overrides via URIs.
- Single-pass RFC 3986 percent-decoding (`+` is never converted to space in query strings); rejection of duplicate parameters, fragments, userinfo/ports, and out-of-range values.
- Backward-compatible with existing Stellarium installations: does not alter `.ssc` handling or Remote Control behavior.

## Native Implementation Outline (C++ / Qt)

- Add a standalone typed `StelUriHandler` parser/validator backed by `conformance-vectors.json`.
- Forward incoming URIs from OS handlers (macOS `CFBundleURLTypes` / `QFileOpenEvent`, Windows registry protocol, Linux `.desktop` `x-scheme-handler/stellarium`) to the running instance via `QLocalSocket` or queue them during startup.
- Dispatch directly to `StelMovementMgr::moveToJ2000`, `StelObjectMgr`, and `StelCore` without requiring the Remote Control plugin.

## Draft Specification & Reference Bridge

- Formal Draft Specification (`Draft / Proposed`, RFC 2119/8174): https://github.com/eboily/Stellarium_Bridge/blob/main/docs/protocol/stellarium-uri-proposal.md
- Conformance Test Vectors (JSON): https://github.com/eboily/Stellarium_Bridge/blob/main/docs/protocol/conformance-vectors.json
- macOS Reference Bridge Implementation (Swift + Remote Control API): https://github.com/eboily/Stellarium_Bridge

Feedback on command scope, parameter conventions, and single-instance routing on macOS/Windows/Linux is very welcome!
