import SwiftUI

public struct AboutView: View {
    public init() {}

    public var body: some View {
        VStack(spacing: 12) {
            Image(systemName: "sparkles")
                .font(.system(size: 40))
                .foregroundStyle(Color.accentColor)
            Text("Stellarium Bridge")
                .font(.title2.bold())
            Text("Version 0.1.0")
                .font(.caption)
                .foregroundStyle(.secondary)
            Text("Native macOS coordinate parser, clipboard bridge, and provisional stellarium:// deep-link handler for Stellarium Desktop.")
                .font(.callout)
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
            Divider()
            Text("Communicates locally with Stellarium's Remote Control HTTP API. Not an official Stellarium release.")
                .font(.caption2)
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
        }
        .padding(24)
        .frame(width: 340)
    }
}
