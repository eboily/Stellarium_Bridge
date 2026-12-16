# Testing & Verification Report

**Test Execution Date:** 2026-12-16  
**Host Environment:** macOS `27.2.1` (`26B131`, `arm64`), Xcode `27.2` (`27B52`), Swift `6.4.2`  
**Installed Stellarium Verified:** Stellarium Desktop `26.3.0` (`/Applications/Stellarium.app`, Remote Control OpenAPI `1.1.4`)

---

## 1. Automated Test Suite Summary

Command executed:
```bash
HOME=/tmp/swift-home TMPDIR=/tmp CLANG_MODULE_CACHE_PATH=/tmp/clang-cache swift test --disable-sandbox
```

| Test Target | Executed | Passed | Failed | Skipped | Scope Verified |
|---|---:|---:|---:|---:|---|
| `CelestialCoordinatesTests` | 13 | 13 | 0 | 0 | All 17 mandatory §5.1 literal inputs, Unicode substitutions, negative-zero Dec, poles/wrap/carry, bounds & invalid syntax, ambiguity policies, FITS WCS (full/reversed/units/alternate/non-equatorial), decimal comma, prose filtering, cardinals, IAU `iauBi00` ICRS↔J2000 vectors, 500 random round-trips + 500 seeded fuzz inputs |
| `StellariumURITests` | 2 | 2 | 0 | 0 | All 14 valid and 20 invalid vectors in `docs/protocol/conformance-vectors.json`, round-trip canonical idempotence, 8 KiB length cap, control-character rejection |
| `StellariumClientTests` | 5 | 5 | 0 | 0 | Mock HTTP transport asserting exact endpoints, form encoding, J2000 vectors, Basic Auth (`:<password>`), string-encoded `"[x,y,z]"` response parsing, partial success (`goto` ok + `fov` error), 401/3xx redirect/malformed JSON/connection refused, readiness polling, Julian Date J2000.0, concurrent request superseding |
| `StellariumBridgeAppTests` | 4 | 4 | 0 | 0 | `BridgeAppModel` Quick Go parsing, ambiguity selection, zero silent clipboard/network access, silent Paste-and-Go HUD vs. ambiguous fallback, external URI confirmation policies, 2s burst rate limiting, history disable/clear |
| `StellariumLiveIntegrationTests` | 1 | 0 | 0 | 1 | Gated live Stellarium Remote Control test (`STELLARIUM_LIVE_TEST=1` unset) |

**Total Automated Unit / Mock-Integration / App-Model Tests:** **24 passed, 0 failed** (plus **1 gated live test skipped**).

---

## 2. CLI & Release Packaging Verification

- **CLI smoke tests** (`swift run --disable-sandbox stellarium-bridge ...`):
  - `parse '02h 20m 30s, +57◦ 08’' --json` → Exit `0`, RA `35.125°` (`02h20m30.00s`), Dec `+57°08′00.00″`, canonical URI `stellarium://goto?ra=35.125&dec=57.13333333&frame=j2000`.
  - `uri '23:20:48.3 +61:12:06'` → Exit `0`, `stellarium://goto?ra=350.20125&dec=61.20166667&frame=j2000`.
  - `goto '350.20125, 61.201667' --dry-run` → Exit `0`, vector `[0.474700540328,-0.081984355584,0.876320696122]`.
- **Release packaging** (`./scripts/package-release.sh`):
  - Release `StellariumBridgeApp` and `stellarium-bridge` compiled cleanly.
  - `dist/AppIcon.icns` generated (`1,168,273` bytes, valid `icns` format).
  - `plutil -lint "dist/Stellarium Bridge.app/Contents/Info.plist"` → `OK`.
  - `codesign --verify --deep --strict "dist/Stellarium Bridge.app"` → passed (**ad-hoc signed only; not Developer ID signed or notarized**).
  - `dist/StellariumBridge-0.1.0-macOS.zip` created (`sha256: b8163d4e64799a5d86f22108292ea9c53b2d4166b60c85ef4e2c58f1ef08a447`).
  - DMG creation (`hdiutil create`) failed inside the sandbox (`Appareil non configuré`); run `./scripts/package-release.sh` outside the sandbox to produce `.dmg`.

---

## 3. Environment Limitations & Manual / Live Verification Steps

1. **Live Stellarium Remote Control Test — Not Run (Blocked in Sandbox):**
   - Probing `curl -sS --max-time 2 http://127.0.0.1:8090/api/main/status` returned `Direct IP access is not allowed` inside the execution sandbox, and Stellarium Desktop was not running with Remote Control enabled.
   - **How to run manually on macOS:**
     1. Launch `/Applications/Stellarium.app`, enable the **Remote Control** plugin on `127.0.0.1:8090`, and restart Stellarium.
     2. Run:
        ```bash
        STELLARIUM_LIVE_TEST=1 swift test --filter StellariumLiveIntegrationTests
        ```
     3. Verify measured angular pointing errors (printed as `[LIVE] ...: angular error = ... arcsec`), selection/tracking state, and object centering.
2. **UI & Launch Services Deep-Link Verification — Manual Steps Remaining:**
   - Install `dist/Stellarium Bridge.app` into `/Applications` and launch it once.
   - Verify `open 'stellarium://goto?ra=350.20125&dec=61.201667&fov=2'` (cold start, background menu-bar operation, and link click from a Markdown viewer/browser).
   - Verify global shortcut `⌘⇧G` across another foreground app, VoiceOver navigation, and light/dark appearance.
3. **Astropy / ERFA Golden Oracle Regeneration — Not Run:**
   - Neither `astropy` nor `erfa` is installed in Python 3.8 / 3.15 on this host. `Tests/Fixtures/astrometric-reference-vectors.json` was generated analytically from the published IAU 2006 / SOFA `iauBi00` frame bias matrix. To regenerate directly from Astropy/ERFA:
     ```bash
     pip install astropy erfa
     python3 scripts/generate_astropy_oracle.py
     ```
