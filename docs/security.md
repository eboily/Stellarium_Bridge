# Security & Privacy Model

## 1. Threat Model & Trust Boundaries

Every external input—both `stellarium://` / `stellarium-bridge://` URLs launched via macOS Launch Services and arbitrary clipboard text—is treated as **untrusted**.

| Attack Surface | Mitigation |
|---|---|
| Malicious URI invoking shell, files, scripts, or arbitrary endpoints | Strict command allowlist (`goto`, `object`, `launch`, `time`, `location`, `paste`); strict parameter allowlist; endpoint override parameters rejected; no script/file/shell execution paths. |
| URL parser smuggling / double encoding / `+` confusion | Custom byte-level RFC 3986 parser decodes `%XX` **once**, never translates `+` to space, rejects duplicate keys, authority userinfo/ports, fragments, and control characters (`< 0x20`, `0x7F`). |
| Parser ReDoS / memory exhaustion | Bounded inputs: `8 KiB` max URI length, `128 KiB` max coordinate/clipboard input; deterministic linear tokenizers and anchored patterns. |
| Repeated deep-link DoS | Sliding-window rate limit (max 10 URIs per 2 seconds) and 250ms identical-URI burst coalescing. |
| Silent state-changing links or clipboard exfiltration | `time`, `location`, and `paste` default to `.confirm` (explicit user prompt); clipboard is read **only** on explicit user invocation/consent, never polled; zero telemetry or external network calls. |
| HTTP redirect / SSRF / credential leakage | `URLSessionHTTPTransport` blocks all HTTP `3xx` redirects; HTTP traffic goes strictly to the user-configured host/port; Remote Control passwords live in macOS Keychain (never `UserDefaults`, CLI flags, or logs). |
| Unified system log leakage | All `OSLog` (`Logger`) entries annotate raw clipboard strings, coordinate inputs, and URIs with `privacy: .private`. |

---

## 2. Network & Transport Security

- **Loopback Default:** Connects to `http://127.0.0.1:8090` by default.
- **Plain HTTP Warning:** Stellarium's Remote Control plugin does not natively serve TLS. When the user configures a non-loopback host, Preferences displays an explicit plain-HTTP warning.
- **ATS & Local Network Privacy:** `Info.plist` sets `NSAllowsLocalNetworking = true` (never blanket `NSAllowsArbitraryLoads`) and provides `NSLocalNetworkUsageDescription` for macOS 15+ LAN access.

---

## 3. Distribution, Entitlements & Signing

- **Default Distribution (Non-Sandboxed, Hardened Runtime when Developer ID signed):**
  - Allows `NSWorkspace.shared.openApplication(at:)` for any user-selected `Stellarium.app`.
  - Allows Carbon `RegisterEventHotKey` global shortcuts without Accessibility or Input Monitoring permissions.
  - Allows configurable localhost/LAN Remote Control ports.
- **Future App Sandbox Notes:** Enabling `com.apple.security.app-sandbox` (for Mac App Store) would additionally require `com.apple.security.network.client` and security-scoped bookmarks (`com.apple.security.files.user-selected.read-only`) to launch a user-selected `Stellarium.app` bundle outside the container.
- **Current Build Signing Status:** `scripts/build-app.sh` produces an **ad-hoc signed** build (`codesign --sign -`) unless a Developer ID identity is supplied via `CODESIGN_IDENTITY`. Ad-hoc builds are **not** Developer ID signed or Apple-notarized.
