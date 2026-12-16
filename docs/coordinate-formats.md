# Coordinate Grammars, Frames, and Precision

## 1. Supported & Unsupported Input Matrix

| Category | Example | Status | Notes |
|---|---|---|---|
| Decimal degrees | `350.20125, 61.201667` | Supported | Unlabeled RA `< 24` triggers ambiguity policy |
| Explicit degrees | `350.20125° +61.201667°` | Supported | Also accepts `deg`, `◦` |
| HMS/DMS letters | `23h20m48.3s +61d12m06s` | Supported | Case-insensitive `h/d/m/s` |
| HMS/DMS symbols | `23h20m48.3s +61°12′06″` | Supported | Supports `° ◦ º ′ ″ ’ ” ' "` |
| Colon-separated | `23:20:48.3 +61:12:06` | Supported | Conventional RA hours, Dec degrees |
| SIMBAD space-separated | `23 20 48.3 +61 12 06` | Supported | 2- or 3-part RA/Dec |
| Slash-separated | `23h20m48.3s / +61°12′06″` | Supported | Common in Stellarium/Aladin copy formats |
| Decimal hours | `23.34675h +61.201667°` | Supported | Explicit `h`/`hr`/`hrs`/`hour` |
| Decimal minutes | `23h 20.805m +61° 12.1′` | Supported | Fractional minutes without seconds |
| Omitted trailing seconds | `02h 20m 30s, +57◦ 08’` | Supported | Requires explicit unit markers |
| Mixed sexagesimal/decimal | `23h20m48.3s +61.201667°` | Supported | Explicit units disambiguate |
| Inline frame tags | `ICRS 350.20125 +61.201667`, `... (J2000)` | Supported | Prefix, suffix, or parenthesized |
| Named fields | `RA=350.20125 DEC=61.201667` | Supported | `RA`, `R.A.`, `Dec`, `Declination`, `=` or `:` |
| JSON | `{"ra":350.20125,"dec":61.201667}` | Supported | Rejects duplicate keys & `NaN`/`Inf` |
| CSV-escaped JSON | `"{""ra"":350.20125,""dec"":61.201667}"` | Supported | RFC 4180 unquoting |
| FITS WCS | `CRVAL1 = 350.20125\nCRVAL2 = 61.201667` | Supported | Full WCS (`CTYPEi`, `CUNITi`, `RADESYS`, `EQUINOX`), reversed axes, 80-char blocks, `/` comments; bare `CRVAL` warns |
| Amateur FITS (`OBJCTRA`/`OBJCTDEC`) | `OBJCTRA = '23 20 48.3'` | Supported | Emits explicit non-WCS warning |
| Labeled prose | `Located at RA 23h20m48.3s and Dec +61°12′06″` | Supported | Ignores dates, distances, catalog IDs |
| Localized decimal comma | `350,20125; +61,201667` | Supported | Requires `;`, `, `, or unit suffixes |
| Compact IAU catalog IDs | `2MASS J23204830+6112060`, `J232048.3+611206` | Rejected | Avoids false coordinate extraction |
| Non-equatorial systems | `GLON-TAN`/`GLAT-TAN`, Galactic `l, b`, Ecliptic, Alt/Az | Rejected | Fails explicitly with `unsupported_coordinate_system` |

---

## 2. Normalization, Ambiguity, and Range Rules

- **Contextual Unicode normalization:** `°`, `◦`, `º` → `°`; `′` → `'`; `″` → `"`; Unicode minus `−` / dashes → `-`; nonbreaking/thin spaces → ASCII space. Curly apostrophes (`’`, `‘`) become `'` only when following a digit and followed by whitespace, digit, or delimiter so unrelated prose apostrophes remain intact.
- **Unlabeled decimal RA policy:** When RA has no explicit `h`/`°` unit and `0 ≤ RA < 24`, both degree (`RA°`) and hour (`RA × 15°`) interpretations are valid. Under the default `.ambiguous` policy, both candidates are returned and automatic navigation refuses to guess.
- **Explicit degree sexagesimal RA:** Notations such as `12°30′00″ +45°18′00″` are unambiguously degrees (`12.5°`), never hours.
- **Validation bounds:**
  - RA in `[0, 360)` degrees (`24h` / `360°` wraps to `0°` when `wrapExactUpperBound == true`; negative RA rejected under `.strict`).
  - Dec in `[-90, +90]` degrees; negative-zero declination (e.g., `-00°30′00″` = `-0.5°`) preserves sign across the full DMS magnitude.
  - Minutes and seconds strictly in `[0, 60)`; fractional primary/minutes forbidden when smaller components follow.
  - Rounding carry in formatting (`23h59m59.999999s` → `00h00m00.00s`, `+89°59′59.999″` → `+90°00′00.0″`).

---

## 3. Reference Frames & Precision Budget

- **Syntax vs. Frame:** Syntax never implies a reference frame. When frame metadata is absent, the configured default (`FK5 / J2000.0`) is applied and flagged (`frameIsAssumed = true`).
- **ICRS ↔ FK5 J2000.0:** Implemented using the exact IAU 2006 / SOFA `iauBi00` frame bias matrix (`dα₀ = -0.0146″`, `ξ₀ = -0.0166170″`, `η₀ = -0.0068192″`).
- **Other Frames (`FK4/B1950`, `JNow`):** Parsed and typed when labeled, but transformations to J2000 fail explicitly with `unsupported_frame_transformation` until oracle-verified against Astropy/SOFA.
- **Precision Budget:**
  - Pure parsing & sexagesimal conversion tolerance: `< 1e-10°` (`< 0.00036 mas`).
  - ICRS ↔ J2000 frame bias vs. SOFA `iauBi00`: `< 1e-4″` (`< 0.1 mas`).
  - Canonical `stellarium://` URI serialization (8 decimal places): `≤ 5e-9°` (`< 0.02 mas`).
  - Live Stellarium pointing verification: subject to Stellarium's internal J2000 projection/display settling (measured when live Remote Control is reachable).
