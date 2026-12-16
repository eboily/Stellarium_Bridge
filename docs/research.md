# Preliminary Research & Verification Findings

**Date:** 2026-12-16  
**Verified Stellarium Installation:** Stellarium Desktop `26.3.0` (`/Applications/Stellarium.app`, `CFBundleIdentifier = org.stellarium.Stellarium`)  
**Verified Remote Control OpenAPI Spec:** `1.1.4` (`/Applications/Stellarium.app/Contents/Resources/webroot/docs/stelOpenAPI.yaml`)  
**Host Build Environment:** macOS `27.2.1` (`26B131`, `arm64`), Xcode `27.2` (`27B52`), Swift `6.4.2`

This document strictly separates **verified facts** observed directly from primary sources and the local installation, **assumptions** where live runtime behavior could not yet be exercised, and **design proposals** for Stellarium Bridge and the upstream `stellarium://` protocol.

---

## 1. Existing Stellarium Capabilities & Upstream Status

### Verified Facts
1. **No native URI scheme in Stellarium Desktop `26.3.0`:**
   - Inspection of `/Applications/Stellarium.app/Contents/Info.plist` via `plutil -p` shows `CFBundleDocumentTypes` registers only `.ssc` scripts (`application/x-stellarium-script`) and contains **no `CFBundleURLTypes`** entry.
   - Upstream searches of `github.com/Stellarium/stellarium` confirm Stellarium Desktop does not currently implement or register a `stellarium://` custom URI scheme or deep-link handler.
2. **Existing external automation mechanisms in Stellarium:**
   - **Remote Control plugin:** Built-in Qt HTTP server (default port `8090`, disabled by default with `autostart = false` and `use_password = false`), exposing REST endpoints under `/api/...` and an embedded Swagger/OpenAPI spec (`stelOpenAPI.yaml` v1.1.4 in 26.3.0).
   - **Scripting (`.ssc`):** Local script files or `POST /api/scripts/direct` / `POST /api/scripts/run`.
   - **Stellarium Web (`stellarium-web.org` / `stellarium-web-engine`):** Browser-based planetarium using standard HTTP(S) routing and query parameters, separate from Stellarium Desktop.
3. **Existing astronomical linking/messaging standards:**
   - **IVOA SAMP (Simple Application Messaging Protocol):** Desktop/web publish-subscribe XML-RPC/Web Profile hub protocol (`coord.pointAt.sky`, `table.load.votable`) used by Aladin, TOPCAT, SAOImageDS9, and AstroImageJ. SAMP requires a running hub and multi-step registration rather than passive clickable document links.
   - **`ivo://` URI scheme:** IANA-registered IVOA resource identifier scheme for Virtual Observatory registry records, not sky-navigation commands.

### Design Conclusion
- A lightweight `stellarium://` custom URI scheme fills a genuine gap for stateless deep links from Markdown notes, PDFs, browser pages, FITS viewers, and catalog tools without requiring a running SAMP hub or pre-configured HTTP scripting.

---

## 2. Stellarium Remote Control API v1.1.4 Verification

All endpoint paths, HTTP methods, content types, and parameter names below were **directly verified** against `/Applications/Stellarium.app/Contents/Resources/webroot/docs/stelOpenAPI.yaml` (version `1.1.4`) and `/Applications/Stellarium.app/Contents/Resources/webroot/js/api/remotecontrol.js`:

### Verified Facts
1. **Transport & Encoding:**
   - Plain HTTP (no built-in TLS in the Remote Control plugin).
   - `POST` endpoints expect `application/x-www-form-urlencoded` request bodies (confirmed in `stelOpenAPI.yaml` `requestBody.content`).
   - Authentication (when `use_password = true`): Standard HTTP Basic Authentication (`Authorization: Basic <base64(":<password>")>`) with an **empty username** and the configured password; fails with HTTP `401 Unauthorized`.
2. **`GET /api/main/status`** (optional query `actionId`, `propId`):
   - Returns JSON containing `location` (`name`, `role`, `planet`, `latitude`, `longitude`, `altitude`, `region`, `state`, `landscapeKey`), `time` (`jday`, `deltaT`, `gmtShift`, `timeZone`, `utc`, `local`, `isTimeNow`, `timerate`), `selectioninfo` (HTML/text string), and `view` (`fov`).
3. **`GET /api/main/view`** (optional query `coord=j2000|jNow|altAz`, `ref=on|off|auto`):
   - Returns JSON with keys `"j2000"`, `"jNow"`, `"altAz"`.
   - **Important API quirk verified in `stelOpenAPI.yaml`:** The values are **JSON strings** encoding 3-element arrays (`"[x,y,z]"`), not raw JSON arrays! Client decoding must accept both string-encoded `"[x,y,z]"` and native `[x,y,z]` arrays.
   - Coordinate vector convention (right-handed equatorial):
     - `x = cos(δ) * cos(α)`
     - `y = cos(δ) * sin(α)`
     - `z = sin(δ)`
4. **`POST /api/main/view`**:
   - Parameters (`application/x-www-form-urlencoded`): `j2000` (`"[x, y, z]"`), `jNow` (`"[x, y, z]"`), `ref` (`on|off|auto`), `altAz` (`"[x, y, z]"`), `az`, `alt`.
   - Calls `StelMovementMgr::setViewDirectionJ2000` for an immediate camera direction update. Returns `200 text/plain` (`ok`) or `400` on invalid format.
5. **`POST /api/main/focus`**:
   - Parameters (`application/x-www-form-urlencoded`):
     - Empty body: clears current selection/focus.
     - `target` (string) + optional `mode` (`center` [default] | `zoom` | `mark`): looks up localized name first, then English name; selects and centers/zooms/marks.
     - `position` (`"[x, y, z]"` in J2000 frame): calls `StelMovementMgr::moveToJ2000` (smooth slew). `mode` has no effect when `position` is used; `target` takes precedence if both `target` and `position` are supplied.
   - Returns `200` or `400` (`invalid position format`).
6. **`POST /api/main/fov`**:
   - Parameter (`application/x-www-form-urlencoded`): `fov` (number, **vertical field of view in degrees**).
   - Note: While community posts occasionally mention a `duration` parameter, `stelOpenAPI.yaml` v1.1.4 in Stellarium 26.3.0 documents **only `fov`** on `/api/main/fov`. Stellarium Bridge sends only the verified `fov` parameter.
7. **`POST /api/main/time`**:
   - Parameters: `time` (Julian Day float, J2000.0 = `2451545.0`), `timerate` (Julian days per real second; real-time = `1/86400`, `0` pauses).
8. **`POST /api/location/setlocationfields`**:
   - Parameters: `id` (if given, overrides all other parameters), `latitude` (WGS84 degrees), `longitude` (WGS84 degrees, east-positive), `altitude` (metres above MSL), `name`, `region`, `planet`.
9. **Object Lookup:**
   - `GET /api/objects/find?str=<query>` → JSON array of matching object identifier strings.
   - `GET /api/objects/info?name=<name>&format=json` → JSON object metadata.

### Assumptions Pending Live Runtime Verification
- Exact slew settling duration of `POST /api/main/focus` (`moveToJ2000`) and whether `POST /api/main/focus` with `position` clears a previously selected object or enables equatorial tracking (`actionToggle_Mount_Equatorial` / `StelMovementMgr` tracking state) require live verification against a running instance with Remote Control enabled.
- Therefore, `StellariumClient` keeps `POST /api/main/focus` (`smoothFocus`) and `POST /api/main/view` (`instantView`) explicitly distinct, optionally verifies pointing via `GET /api/main/view?coord=j2000` after settling, and records live pointing error in `StellariumLiveIntegrationTests`.

---

## 3. Astronomical Frames & Scientific Standards

### Verified Facts
1. **ICRS vs. FK5 J2000.0 (IAU 2006 / SOFA `iauBi00`):**
   - ICRS and FK5 J2000.0 differ by the IAU frame bias (tens of milliarcseconds, well under typical planetarium FOVs, yet scientifically distinct).
   - Using published IAU 2006 / SOFA `iauBi00` bias angles (`dα₀ = -0.0146″`, `ξ₀ = -0.0166170″`, `η₀ = -0.0068192″`), the orthogonal bias matrix `R_B = R₁(-η₀) · R₂(ξ₀) · R₃(dα₀)` transforms ICRS vectors to FK5 J2000 vectors (`v_J2000 = R_B · v_ICRS`), and its transpose transforms FK5 J2000 back to ICRS.
2. **FITS WCS (`CRVALi`, `CTYPEi`, `CUNITi`, `RADESYS`, `EQUINOX`):**
   - Per NASA/GSFC FITS WCS Paper I & II (Greisen & Calabretta 2002; Calabretta & Greisen 2002):
     - `CRVAL1` is not guaranteed to be RA (axes can be swapped, e.g., `CTYPE1 = 'DEC--TAN'`, `CTYPE2 = 'RA---TAN'`, or non-equatorial such as `GLON-TAN`/`GLAT-TAN`).
     - `CUNITi` defaults to `'deg'` when omitted, and may explicitly specify `'rad'`, `'arcmin'`, or `'arcsec'` (or `'deg'`).
     - `RADESYS` defaults to `'ICRS'` when `EQUINOX` is absent, `'FK5'` when `EQUINOX >= 1984.0`, and `'FK4'` when `EQUINOX < 1984.0`.
     - FITS cards may contain inline `/` comments and `D` exponential markers (e.g., `3.5020125D+02`).
     - `CRVAL` is the reference world coordinate at `CRPIX`, not necessarily the geometric image center.
3. **Other Frames (`FK4/B1950`, `JNow`):**
   - `FK4/B1950` requires E-terms of aberration removal and epoch-dependent proper motion/precession; `JNow` is ambiguous across mean-of-date, true-of-date, and apparent/refracted coordinates. Per §5.5, unsupported transformations fail explicitly until oracle-tested against Astropy/SOFA.

---

## 4. URI Standards & macOS Platform Findings

### Verified Facts
1. **RFC 3986, RFC 7595, RFC 2119 / RFC 8174:**
   - RFC 3986 defines `scheme ":" hier-part [ "?" query ] [ "#" fragment ]`. Scheme and authority (`host`) are case-insensitive (`stellarium://GOTO?...` normalizes authority to `goto`).
   - Query components in RFC 3986 do **not** treat `+` as a space (`+` as space is specific to `application/x-www-form-urlencoded`); strict URI parsers must keep literal `+` or require `%2B` and decode `%XX` escapes exactly once.
   - RFC 7595 distinguishes provisional vs. permanent IANA URI scheme registration; maintainer coordination with upstream Stellarium is required before pursuing any official registration.
2. **macOS Launch Services, MenuBarExtra & Sandbox Behavior:**
   - Under macOS `MenuBarExtra` with `LSUIElement = true`, SwiftUI's `onOpenURL` scene modifier can fail to receive cold-start or background Apple Event `GURL` URLs unless paired with an `NSApplicationDelegateAdaptor` implementing `application(_:open:)`.
   - `NSWorkspace.shared.urlForApplication(toOpen: URL(string: "stellarium://")!)` accurately queries the active Launch Services handler for conflict diagnostics.
   - Direct non-sandboxed distribution (with Hardened Runtime when Developer ID signed) allows `NSWorkspace.shared.openApplication(at:)` for any user-selected `Stellarium.app`, Carbon `RegisterEventHotKey` global shortcuts without Accessibility/Input Monitoring prompts, and configurable localhost/LAN HTTP connections (`NSAllowsLocalNetworking = true`, `NSLocalNetworkUsageDescription`).
   - App Sandbox (`com.apple.security.app-sandbox`) would block launching arbitrary user-picked `.app` bundles without security-scoped bookmarks (`com.apple.security.files.user-selected.read-only`) or temporary exceptions.

---

## 5. Primary Reference URLs

- Stellarium Repository: <https://github.com/Stellarium/stellarium>
- Stellarium Remote Control API Docs: <https://stellarium.org/doc/head/remoteControlApi.html>
- Stellarium Remote Control Overview: <https://stellarium.org/doc/head/remoteControlDoc.html>
- Stellarium `StelMainScriptAPI`: <https://stellarium.org/doc/head/classStelMainScriptAPI.html>
- IETF RFC 3986 (URI Generic Syntax): <https://www.rfc-editor.org/rfc/rfc3986>
- IETF RFC 7595 (URI Scheme Registration): <https://www.rfc-editor.org/rfc/rfc7595>
- IETF RFC 2119 & RFC 8174 (Normative Keywords): <https://www.rfc-editor.org/rfc/rfc2119>, <https://www.rfc-editor.org/rfc/rfc8174>
- IAU SOFA & ERFA: <https://www.iausofa.org/>, <https://github.com/liberfa/erfa>
- Astropy Coordinates: <https://docs.astropy.org/en/stable/coordinates/>
- NASA FITS WCS: <https://fits.gsfc.nasa.gov/fits_wcs.html>
- SIMBAD Astronomical Database: <https://simbad.u-strasbg.fr/simbad/>
- IVOA SAMP Standard: <https://www.ivoa.net/documents/SAMP/>
