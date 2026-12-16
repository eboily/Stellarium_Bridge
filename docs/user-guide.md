# User Guide — Stellarium Bridge

## 1. Enabling Stellarium Remote Control

Stellarium Bridge communicates with Stellarium Desktop through Stellarium's built-in **Remote Control** plugin (disabled by default):

1. Open **Stellarium Desktop**.
2. Open **Configuration** (`F2` or `⌘,`) → **Plugins** → **Remote Control**.
3. Check **Load at startup**.
4. Click **Configure**:
   - Ensure **Server enabled** is checked.
   - Default port is `8090` (`127.0.0.1:8090`).
   - Optionally enable password protection (set the same password in **Stellarium Bridge → Preferences → Connection**).
5. Restart Stellarium.

---

## 2. Everyday Workflows

### Quick Go (`⌘G` from menu bar)
1. Click the reticle icon in the macOS menu bar → **Quick Go…**.
2. Paste any equatorial coordinate representation into the single text box—never split RA and Dec manually:
   - `350.20125, 61.201667`
   - `23h20m48.3s +61°12′06″`
   - `23:20:48.3 +61:12:06`
   - `23 20 48.3 +61 12 06`
   - `23h20m48.3s / +61°12′06″`
   - `RA=350.20125 DEC=61.201667`
   - `{"ra":350.20125,"dec":61.201667}`
   - `CRVAL1 = 350.20125` / `CRVAL2 = 61.201667`
   - `Located at RA 23h20m48.3s and Dec +61°12′06″`
3. Inspect the live parsed preview (format, normalized RA/Dec in degrees & HMS/DMS, reference frame, warnings, and assumptions).
4. Optionally enter a target Field of View (°) and press **`⌘↩`** (or click **Go**). Press **`Esc`** to cancel or close.

### Global Paste & Go (`⌘⇧G`)
1. Copy coordinates in any PDF, browser, SIMBAD page, FITS viewer, or spreadsheet.
2. Press **`⌘⇧G`** (customizable in Preferences → Shortcuts & History).
3. If the clipboard parses unambiguously, Stellarium centers immediately and displays a brief HUD confirmation.
4. If the input is ambiguous (for example, `12.5, 45.3` where RA `< 24` could be degrees or hours) or invalid, the Quick Go panel opens so you can choose the intended interpretation explicitly.

### Deep Links (`stellarium://`)
Click or open links from Markdown notes, scripts, or browsers:

```bash
open 'stellarium://goto?ra=350.20125&dec=61.201667&fov=2'
open 'stellarium://object/NGC7635?mode=zoom'
open 'stellarium://object/C%2F2023%20A3'
open 'stellarium://launch'
```

Links that modify simulation time (`stellarium://time?...`), observer location (`stellarium://location?...`), or request clipboard reading (`stellarium-bridge://paste`) prompt for confirmation by default (configurable in **Preferences → Links & Security**).

---

## 3. Troubleshooting

- **Menu bar shows Disconnected:** Confirm Stellarium is running with Remote Control enabled on the matching host/port (`127.0.0.1:8090` by default).
- **HTTP 401 Authentication error:** Enter the Stellarium Remote Control password in **Preferences → Connection** and click **Save** (stored in macOS Keychain).
- **`stellarium://` links do not open Stellarium Bridge:** Copy `dist/Stellarium Bridge.app` to `/Applications` and launch it once so macOS Launch Services registers its `CFBundleURLTypes`, then verify the handler under **Preferences → Links & Security**.
- **Global shortcut conflict:** Record a new shortcut under **Preferences → Shortcuts & History** if another application already claims `⌘⇧G`.
