# Stellarium Custom URI Integration Protocol (`stellarium://`)

**Status:** **Draft / Proposed** (not an official Stellarium standard and not registered with IANA)  
**Version:** `1`  
**Date:** 2026-12-16  
**Authors:** Stellarium Bridge Contributors

> [!NOTE]
> This specification is a **Draft / Proposed** technical document submitted for community and maintainer review. Stellarium Desktop does not currently register or handle `stellarium://` URIs natively.

---

## 1. Abstract, Motivation, Scope & Non-Goals

### 1.1 Abstract
This document specifies a minimal, platform-independent custom Uniform Resource Identifier (URI) scheme, `stellarium://`, enabling external documents, astronomical web portals, FITS viewers, observing logs, and scripts to request Stellarium Desktop to center on celestial coordinates, select catalog objects, or launch.

### 1.2 Motivation & Scientific Use Cases
Astronomers, educators, and amateur observers frequently copy coordinates or object identifiers across Stellarium Desktop, SIMBAD, Aladin, Gaia/2MASS catalogs, FITS header inspectors, Markdown observing notes, and observation-planning sheets. Today, desktop links in Markdown, PDFs, or web browsers cannot open a specific sky position directly in Stellarium Desktop.

Concrete use cases:
- **Observing Logs & Lab Manuals:** Embed clickable links such as `stellarium://object/NGC7635?mode=zoom` or `stellarium://goto?ra=350.20125&dec=61.201667&frame=j2000&fov=2` in Markdown/HTML notebooks.
- **Catalog & FITS Viewers:** Open a sky region directly from a FITS WCS (`CRVAL1`/`CRVAL2`) viewer or catalog table without manually re-entering RA/Dec.
- **Planetarium & Outreach Handouts:** Share reproducible sky views across macOS, Windows, and Linux desktops.

### 1.3 Scope & Non-Goals
- **In Scope:** Deterministic syntax, semantics, security boundaries, and platform registration guidance for `goto`, `object`, `launch`, and optional `time`/`location` commands.
- **Non-Goals:** Replacing Stellarium's Remote Control HTTP API, replacing IVOA SAMP (`coord.pointAt.sky`) for multi-tool live telemetry, enabling arbitrary `.ssc` script execution via URLs, or requiring a running HTTP server in a future native Stellarium implementation.

---

## 2. Normative Terminology

The key words "**MUST**", "**MUST NOT**", "**REQUIRED**", "**SHALL**", "**SHALL NOT**", "**SHOULD**", "**SHOULD NOT**", "**RECOMMENDED**", "**NOT RECOMMENDED**", "**MAY**", and "**OPTIONAL**" in this document are to be interpreted as described in BCP 14 ([RFC 2119](https://www.rfc-editor.org/rfc/rfc2119), [RFC 8174](https://www.rfc-editor.org/rfc/rfc8174)) when, and only when, they appear in all capitals, as shown here.

---

## 3. Current Limitations & Related Work

Verified against Stellarium Desktop `26.3.0` (`org.stellarium.Stellarium`, Remote Control OpenAPI `1.1.4`):
1. **Desktop URI Handling:** Stellarium Desktop registers `.ssc` script file associations (`CFBundleDocumentTypes` on macOS) and exposes no `CFBundleURLTypes` or custom URI scheme handler.
2. **Remote Control Plugin:** Stellarium provides an optional local HTTP server (`/api/main/status`, `/api/main/focus`, `/api/main/view`, `/api/main/fov`, `/api/main/time`, `/api/location/setlocationfields`), disabled by default (`autostart = false`), which requires the user to pre-launch Stellarium and enable the plugin before external tools can send HTTP requests.
3. **Stellarium Web (`stellarium-web.org`):** Uses `https://` web routing for the browser planetarium and does not launch or control the local Stellarium Desktop application.
4. **IVOA Standards (`SAMP` and `ivo://`):**
   - **IVOA SAMP** requires an active hub and XML-RPC/Web-Profile client registration; it is designed for interactive runtime messaging between live VO tools rather than stateless clickable links in static documents.
   - **`ivo://`** is an IANA-registered Virtual Observatory resource identifier scheme for registry metadata, not sky-viewing commands.
   Reusing `ivo://` or SAMP directly for clickable desktop planetarium links would violate `ivo://` semantics or require a continuously running SAMP hub. A dedicated URI scheme complements SAMP without competing with it.

---

## 4. Rationale: URI Scheme vs. HTTP API, Scripting & Web URLs

- **Versus Remote Control HTTP API:** HTTP requests (`http://127.0.0.1:8090/...`) fail if Stellarium is not running, cannot serve as cold-launch hyperlinks from PDFs/Markdown/notes, and introduce browser mixed-content/CORS barriers.
- **Versus `.ssc` Scripts:** Script execution carries full scripting side effects; a constrained URI grammar gives an explicit, auditable, low-privilege command surface.
- **Versus `https://stellarium-web.org`:** Web URLs open a browser rather than local desktop catalogs, custom landscapes, telescope plugins, or offline planetarium installations.

---

## 5. Scheme Name & RFC 7595 Registration Considerations

This proposal uses `stellarium` (`stellarium://`) for the portable protocol and `stellarium-bridge` (`stellarium-bridge://`) as a bridge-specific namespace for local convenience actions (such as `paste`).

Under [RFC 7595](https://www.rfc-editor.org/rfc/rfc7595):
- **Provisional vs. Permanent Registration:** Any future IANA registration of `stellarium` **SHOULD** be pursued only with explicit approval of the upstream Stellarium maintainers. Independent bridge implementations **MUST NOT** claim exclusive ownership of `stellarium://` or impersonate official Stellarium bundle identifiers.
- **Collision & Migration:** Bridge implementations **SHOULD** register `stellarium-bridge://` alongside provisional `stellarium://` support and document how to yield `stellarium://` if a future native Stellarium release registers it.

---

## 6. Formal Syntax (ABNF Checked Against RFC 3986)

The URI subset conforms to the generic syntax of [RFC 3986](https://www.rfc-editor.org/rfc/rfc3986).

```abnf
stellarium-uri   = scheme "://" command [ path-part ] [ "?" query-part ]
scheme           = "stellarium" / "stellarium-bridge"
command          = "goto" / "object" / "launch" / "time" / "location" / "paste"

path-part        = "/" segment-nz           ; permitted only for "object"
segment-nz       = 1*( pchar )              ; RFC 3986 pchar; literal "/" encoded as %2F

query-part       = query-pair *( "&" query-pair )
query-pair       = key "=" value
key              = 1*( unreserved / pct-encoded )
value            = *( pchar / "/" / "?" )   ; RFC 3986 query chars; "+" is literal, NOT space

; Application-level value grammars (after single percent-decoding):
dec-number       = [ "+" / "-" ] ( 1*DIGIT [ "." 1*DIGIT ] / "." 1*DIGIT )
unsigned-decimal = 1*DIGIT [ "." 1*DIGIT ] / "." 1*DIGIT
frame-id         = "j2000" / "icrs"         ; case-insensitive
focus-mode       = "center" / "zoom" / "mark"
utc-rfc3339      = 4DIGIT "-" 2DIGIT "-" 2DIGIT "T"
                   2DIGIT ":" 2DIGIT ":" 2DIGIT [ "." 1*6DIGIT ] "Z"
```

### Generic vs. Semantic Constraints
1. **Authority:** The RFC 3986 `authority` production carries the `command`. Userinfo (`user@`), ports (`:8090`), and percent-encoding inside `authority` **MUST** be rejected. Per RFC 3986 §3.2.2, `scheme` and `command` (`host`) **MUST** be compared case-insensitively and normalized to lowercase.
2. **Fragments:** `#fragment` components **MUST** be rejected.
3. **Input Size:** Receivers **SHOULD** enforce a bounded maximum URI length (recommended `8192` UTF-8 bytes).
4. **Percent-Decoding:** Implementations **MUST** decode `%XX` sequences **exactly once** and **MUST** reject malformed `%` sequences or invalid UTF-8 byte results. Implementations **MUST NOT** translate `+` to a space (`0x20`) in query strings; spaces **MUST** be encoded as `%20` and literal `+` signs in values **SHOULD** be encoded as `%2B` (and if unencoded `+` appears in `coords`, it remains `+`, never a space).
5. **Duplicate & Unknown Parameters:** Duplicate query parameter keys (case-insensitive) and unknown query parameter keys **MUST** be rejected.

---

## 7. Commands, Units, Frames, and Semantics

### 7.1 Priority Core Commands (Portable Baseline)

#### `goto`
Centers the viewport on equatorial celestial coordinates.
- **Required parameters** (mutually exclusive modes):
  - **Canonical numeric mode (RECOMMENDED):** `ra` (`dec-number`, decimal degrees in `[0, 360)`) and `dec` (`dec-number`, decimal degrees in `[-90, +90]`). Both are **REQUIRED**. `ra=360` **MUST** be rejected in canonical numeric URIs.
  - **Raw coordinate string mode (OPTIONAL):** `coords` (URL-encoded coordinate string such as `23%3A20%3A48.3%20%2B61%3A12%3A06`). `coords` **MUST NOT** be combined with `ra` or `dec`. If `coords` is ambiguous under strict syntax rules, the URI **MUST** fail rather than guessing silently.
- **Optional parameters:**
  - `frame`: `j2000` (FK5 J2000.0, **protocol default** when omitted) or `icrs`. Defaults **MUST NOT** depend on local user preferences. Unsupported frames (`b1950`, `jnow`, etc.) **MUST** fail explicitly.
  - `fov`: `unsigned-decimal`, **vertical** field of view in degrees within `(0, 235]`.
  - `name` or `label` (mutually exclusive): display-only UTF-8 label (`≤ 128` characters, no ASCII control characters `< 0x20` or `0x7F`) for confirmation prompts and history.
  - `v`: protocol version; if present, **MUST** equal `"1"`.

#### `object`
Selects and centers (or zooms/marks) a named sky object in Stellarium's catalogs.
- **Object identifier:** Passed either as a single percent-encoded path segment (`stellarium://object/M31`, `stellarium://object/C%2F2023%20A3`, `stellarium://object/PSR%20B1919%2B21`) or via `?name=...` (`stellarium://object?name=1P%2FHalley`), never both simultaneously. Multi-segment paths (`stellarium://object/C/2023`) **MUST** be rejected; slashes inside identifiers **MUST** be encoded as `%2F`. Max decoded length: `256` characters.
- **Optional parameters:**
  - `mode`: `center` (default), `zoom`, or `mark`.
  - `fov`: vertical FOV in degrees within `(0, 235]`.
  - `v`: `"1"`.

#### `launch`
Launches or brings Stellarium to readiness without altering pointing. Accepts only optional `v=1`.

### 7.2 Optional / State-Changing / Bridge-Local Commands

#### `time` (OPTIONAL)
- **Required:** `utc` (`utc-rfc3339`, strictly UTC ending in `Z`).
- Implementations **SHOULD** require explicit user confirmation before mutating simulation time from an external link.

#### `location` (OPTIONAL)
- **Required:** `lat` (`[-90, 90]`, WGS84 north-positive degrees) and `lon` (`[-180, 180]`, WGS84 **east-positive** degrees).
- **Optional:** `alt` (`[-12000, 1000000]`, metres above MSL), `name` (`≤ 128` chars), `planet` (`≤ 64` chars, default Earth).
- Implementations **SHOULD** require explicit user confirmation before changing observer location.

#### `paste` (Bridge-Specific Local Convenience, `stellarium-bridge://paste`)
- Requests a one-time clipboard read and coordinate navigation. Implementations **MUST** obtain explicit local user consent/policy authorization before reading the clipboard on external URI invocation.

---

## 8. Canonicalization, Versioning & Error Categories

- **Canonical Serialization:**
  - Lowercase `scheme` and `command`.
  - `goto` emits `ra`, `dec`, `frame` (always explicit), optional `fov`, optional `name`, optional `v`.
  - `object` normalizes `?name=...` to single path segment `/<percent-encoded-name>`, omitting default `mode=center`.
  - Numeric coordinates use period `.` decimal separators (POSIX `C` locale), no trailing whitespace.
- **Versioning:** Omitted `v` implies `v=1`. Unknown `v` values **MUST** fail with `unsupported_version`. Future breaking changes **MUST** increment `v`.
- **Standard Error Categories:** `input_too_large`, `malformed_uri`, `unsupported_scheme`, `unexpected_authority_component`, `unexpected_fragment`, `unsupported_command`, `unsupported_version`, `malformed_percent_encoding`, `duplicate_parameter`, `unsupported_parameter`, `missing_required_parameter`, `conflicting_parameters`, `invalid_parameter_value`, `value_out_of_range`, `unsupported_frame`, `ambiguous_coordinates`. Because custom URIs do not return an HTTP response to callers, handlers **SHOULD** surface clear local UI diagnostics or nonzero CLI exit status.

---

## 9. Security & Privacy Considerations

1. **Untrusted Inputs:** Callers cannot be cryptographically authenticated across desktop URL dispatch. Treat every URI as untrusted.
2. **No Dangerous Capabilities:** Deep links **MUST NOT** execute shell commands, access local files, override remote API host/port/credentials, trigger arbitrary `.ssc` scripts, or issue outbound network requests to URL-specified hosts.
3. **Consent Policies:** State-changing actions (`time`, `location`) and privacy-sensitive actions (`paste`) **SHOULD** require explicit confirmation. `goto`/`object` **MAY** execute automatically under user preference.
4. **Denial-of-Service Mitigation:** Handlers **SHOULD** coalesce duplicate burst invocations and rate-limit rapid link floods.

---

## 10. Platform Integration Notes

- **macOS (Launch Services):** Declare `CFBundleURLTypes` in `Info.plist`. AppKit `NSApplicationDelegate.application(_:open:)` reliably receives cold-start and warm-start Apple Events (`GURL`), including for `LSUIElement` applications.
- **Windows (Registry / MSIX):** Register `HKEY_CURRENT_USER\Software\Classes\stellarium` (`URL Protocol` string value and `shell\open\command` passing `"%1"`) or declare `windows.protocol` in an MSIX manifest. When an instance is already running, forward the URI via single-instance IPC (e.g., `QLocalSocket` / named pipe) rather than spawning duplicate OpenGL windows.
- **Linux (FreeDesktop Desktop Entry):** Add `MimeType=x-scheme-handler/stellarium;` to `org.stellarium.Stellarium.desktop` with `Exec=stellarium --open-url %u` (or `%u` argument), updated via `update-desktop-database`.

---

## 11. Proposed Native Stellarium Architecture (Qt/C++)

A future native implementation in Stellarium Desktop **SHOULD NOT** depend on the Remote Control HTTP plugin:
1. **CLI & Startup Queue:** Accept a positional URI argument (or `--open-url <uri>`) in `main.cpp` / `StelMainView`. If Stellarium is initializing OpenGL/catalogs, enqueue the parsed command in a startup queue and execute once `StelApp::init()` completes.
2. **Single-Instance Forwarding:** Use `QLocalServer`/`QLocalSocket` (or D-Bus activation on Linux) to forward incoming URIs from secondary invocations to the running Stellarium instance.
3. **Typed URI Dispatcher (`StelUriHandler`):** Pure Qt/C++ parser (`QUrl` used carefully with raw `QUrl::FullyEncoded` query inspection to avoid double-decoding and `+`-to-space issues) producing typed `StelUriCommand` structs dispatched directly to `StelMovementMgr::moveToJ2000`, `StelObjectMgr::findAndSelect`, `StelCore::setJD`, and `StelLocationMgr`.

---

## 12. Conformance, Open Questions & Request for Feedback

Machine-readable conformance test vectors covering valid canonicalization and invalid rejection cases are provided in [`conformance-vectors.json`](conformance-vectors.json), ready for execution in both Swift and future C++/Qt test suites.

### Open Questions for Stellarium Maintainers
1. Should `stellarium://goto` default to `smooth` slewing (`moveToJ2000`) or allow an optional `transition=instant|smooth` hint?
2. Is `object/<name>` with `%2F` encoding preferred over `object?name=...`, or should native Stellarium support both as specified here?
3. Would maintainers prefer `stellarium://` time/location commands be excluded entirely from v1 of a native handler, keeping v1 strictly to `goto`, `object`, and `launch`?
4. When a user clicks `stellarium://goto?...` while an existing object is selected, should Stellarium clear the prior selection before moving?

Maintainer and community feedback is warmly invited before pursuing any IANA provisional registration.
