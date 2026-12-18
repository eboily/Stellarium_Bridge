# Idea: Native `stellarium://` Custom URI Scheme Support for Stellarium Desktop

## Problem & Motivation

When working across Stellarium Desktop, Markdown/HTML observing logs, FITS viewers, SIMBAD, and astronomical papers, users have no clickable desktop link to open a sky position or catalog object directly in Stellarium Desktop. Stellarium already has the Remote Control HTTP plugin and `.ssc` script associations, which work well when Stellarium is running and HTTP is enabled, and IVOA SAMP serves live runtime VO messaging—but stateless links in documents and web tools still require manual copy/paste.

## Proposed User Workflow

Clicking or invoking a link such as:
- `stellarium://goto?ra=350.20125&dec=61.201667&frame=j2000&fov=2`
- `stellarium://object/M31`
- `stellarium://object/NGC7635?mode=zoom`
- `stellarium://object/C%2F2023%20A3`
- `stellarium://launch`

launches Stellarium Desktop (or forwards to the running instance) and centers the view on the requested position or object without requiring an HTTP server or `.ssc` scripting.

## Minimal Proposed v1 Scope

To keep an initial native implementation small and low-risk, I suggest limiting v1 strictly to three read-only / view commands:
1. `stellarium://goto?ra=<deg>&dec=<deg>[&frame=j2000|icrs][&fov=<deg>][&name=<label>]`
2. `stellarium://object/<percent-encoded-name>[?mode=center|zoom|mark&fov=<deg>]` (and optionally `?name=...`)
3. `stellarium://launch`

- Canonical `goto` uses decimal degrees (`ra ∈ [0, 360)`, `dec ∈ [-90, 90]`), a fixed `j2000` default frame (independent of locale or user settings), and vertical `fov` in degrees.
- State-changing commands (`time`, `location`) are intentionally left out of v1 (or can be cut completely if maintainers prefer), and clipboard conveniences stay outside the portable scheme.

## Open Questions for Maintainers

1. **Slew behavior:** Should `stellarium://goto` default to smooth slewing (`StelMovementMgr::moveToJ2000`), or should an optional `transition=instant|smooth` parameter be supported?
2. **Object path vs. query:** Is `stellarium://object/<name>` (with `/` encoded as `%2F`, e.g. `C%2F2023%20A3`) preferred over `stellarium://object?name=...`, or should both be accepted?
3. **Selection state:** When `stellarium://goto?...` is invoked while another object is already selected, should Stellarium clear the prior selection before moving?
4. **Single-instance routing:** Which IPC pattern best fits Stellarium across platforms when an instance is already open (e.g., `QFileOpenEvent` on macOS, `QLocalSocket` / Windows registry or MSIX, `.desktop` `x-scheme-handler/stellarium` on Linux)?

## Security, Compatibility & Scheme Ownership

- **Strict allowlist:** No `.ssc` script execution, shell commands, file paths, or network/endpoint overrides via URIs.
- **Deterministic parsing:** Single-pass RFC 3986 percent-decoding (`+` is never converted to space in query strings); reject duplicate parameters, fragments, userinfo/ports, unknown parameters, and out-of-range values.
- **Zero Remote Control dependency:** A native C++/Qt dispatcher (`StelUriHandler`) would route directly to `StelMovementMgr::moveToJ2000`, `StelObjectMgr`, and `StelCore`—keeping Remote Control disabled by default and preserving existing `.ssc` handling.
- **Reference bridge & scheme ownership:** I built an independent open-source macOS reference bridge (*Stellarium Bridge*, tested against Stellarium 26.3.0 via Remote Control) to validate the UX and test vectors. It does not claim ownership of `stellarium://`, no IANA registration has been filed, and the bridge is designed to yield cleanly if Stellarium adds native support.

## Draft Spec, Conformance Vectors & Reference Bridge

- Draft Specification (`Draft / Proposed`, RFC 2119/8174): https://github.com/eboily/Stellarium_Bridge/blob/main/docs/protocol/stellarium-uri-proposal.md
- Machine-readable Conformance Vectors (JSON, reusable in QtTest/C++): https://github.com/eboily/Stellarium_Bridge/blob/main/docs/protocol/conformance-vectors.json
- macOS Reference Bridge Implementation: https://github.com/eboily/Stellarium_Bridge

If this direction looks useful, I would be happy to refine the spec based on your feedback and, once scope is agreed, follow `CONTRIBUTING.md` to open a tracked issue or a minimal C++/Qt PR.
