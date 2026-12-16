import SwiftUI

public struct WelcomeUsageView: View {
    @ObservedObject var model: BridgeAppModel
    @ObservedObject var preferences: PreferencesStore
    var onDismiss: () -> Void

    @State private var copiedExample: String?

    private struct URIExample: Identifiable {
        let id = UUID()
        let title: String
        let uri: String
    }

    private let examples: [URIExample] = [
        URIExample(
            title: "Center on J2000 RA/Dec with 2° FOV",
            uri: "stellarium://goto?ra=350.20125&dec=61.201667&frame=j2000&fov=2"
        ),
        URIExample(
            title: "Parse URL-encoded coordinates",
            uri: "stellarium://goto?coords=23%3A20%3A48.3%20%2B61%3A12%3A06"
        ),
        URIExample(
            title: "Select and zoom on NGC 7635",
            uri: "stellarium://object/NGC7635?mode=zoom"
        ),
        URIExample(
            title: "Object with slash (percent-encoded %2F)",
            uri: "stellarium://object/C%2F2023%20A3"
        ),
        URIExample(
            title: "Launch Stellarium Desktop",
            uri: "stellarium://launch"
        )
    ]

    public init(model: BridgeAppModel, onDismiss: @escaping () -> Void) {
        self.model = model
        self.preferences = model.preferences
        self.onDismiss = onDismiss
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label("Stellarium Bridge — URI Protocol & Usage", systemImage: "link.circle.fill")
                    .font(.headline)
                Spacer()
                Text("v\(AppStartupCLI.appVersion)")
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
            }

            Text("Stellarium Bridge runs in your menu bar (⌘⇧G for Paste & Go) and registers the provisional stellarium:// and stellarium-bridge:// URI schemes.")
                .font(.callout)
                .foregroundStyle(.secondary)

            GroupBox("Protocol Syntax & Commands") {
                VStack(alignment: .leading, spacing: 4) {
                    Text("stellarium://<command>[/<object>][?<params>]")
                        .font(.caption.monospaced().bold())
                        .textSelection(.enabled)
                    Text("• goto: ra (deg [0,360)), dec (deg [-90,90]), frame (j2000|icrs), fov, name, or coords")
                        .font(.caption)
                    Text("• object: /<name> (encode '/' as %2F), mode (center|zoom|mark), fov")
                        .font(.caption)
                    Text("• launch: starts or focuses Stellarium Desktop")
                        .font(.caption)
                    Text("• time / location / stellarium-bridge://paste: confirmation-gated by default")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(6)
            }

            GroupBox("Examples (Click Copy or Run via Terminal `open`)") {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(examples) { ex in
                        HStack(spacing: 8) {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(ex.title)
                                    .font(.caption.bold())
                                Text(ex.uri)
                                    .font(.caption2.monospaced())
                                    .foregroundStyle(.secondary)
                                    .textSelection(.enabled)
                                    .lineLimit(1)
                            }
                            Spacer()
                            Button("Copy") {
                                model.clipboard.writeString(ex.uri)
                                copiedExample = ex.uri
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                    }
                    Divider()
                    Text("CLI help: stellarium-bridge --help  •  App flags: StellariumBridgeApp --help")
                        .font(.caption2.monospaced())
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }
                .padding(6)
            }

            if copiedExample != nil {
                Text("Copied example URI to clipboard.")
                    .font(.caption)
                    .foregroundStyle(.green)
            }

            HStack {
                Toggle("Show on startup", isOn: $preferences.showWelcomeOnStartup)
                    .font(.caption)
                Spacer()
                Button("Open Quick Go…") {
                    onDismiss()
                    model.onShowQuickGo?()
                }
                Button("Close") {
                    onDismiss()
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.cancelAction)
            }
        }
        .padding(18)
        .frame(width: 580)
    }
}
