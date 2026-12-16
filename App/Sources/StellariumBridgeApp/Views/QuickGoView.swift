import SwiftUI
import CelestialCoordinates

public struct QuickGoView: View {
    @ObservedObject var model: BridgeAppModel
    var onDismiss: () -> Void

    public init(model: BridgeAppModel, onDismiss: @escaping () -> Void) {
        self.model = model
        self.onDismiss = onDismiss
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            headerBar

            TextEditor(text: $model.inputText)
                .font(.system(.body, design: .monospaced))
                .frame(minHeight: 74, maxHeight: 110)
                .padding(6)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color(nsColor: .textBackgroundColor)))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.secondary.opacity(0.3)))
                .accessibilityLabel("Coordinate Input")
                .accessibilityHint("Paste or type any equatorial RA and Declination coordinate format.")

            fovRow

            previewSection

            if let status = model.statusMessage {
                Text(status)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }

            actionButtons
        }
        .padding(16)
        .frame(width: 530)
        .onExitCommand {
            if model.isNavigating {
                model.cancelCurrentNavigation()
            } else {
                onDismiss()
            }
        }
    }

    private var headerBar: some View {
        HStack {
            Label("Quick Go to Sky Position", systemImage: "scope")
                .font(.headline)
            Spacer()
            connectionBadge
        }
    }

    private var connectionBadge: some View {
        HStack(spacing: 5) {
            Circle()
                .fill(model.connectionState.isConnected ? Color.green : Color.secondary)
                .frame(width: 8, height: 8)
            Text(model.connectionState.label)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .accessibilityElement(children: .combine)
    }

    private var fovRow: some View {
        HStack(spacing: 8) {
            Text("Optional FOV (°):")
                .font(.caption)
                .foregroundStyle(.secondary)
            TextField("e.g. 2.0", text: $model.fovOverrideText)
                .textFieldStyle(.roundedBorder)
                .frame(width: 90)
                .accessibilityLabel("Field of View in degrees")
            Spacer()
            Button("Probe") {
                Task { await model.probeConnection() }
            }
            .buttonStyle(.borderless)
            .font(.caption)
        }
    }

    @ViewBuilder
    private var previewSection: some View {
        if let cand = model.resolvedCandidate {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("Detected:")
                        .font(.caption.bold())
                    Text(cand.format.rawValue)
                        .font(.caption.monospaced())
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(Color.accentColor.opacity(0.15)))
                    Spacer()
                    Text(cand.coordinate.frame.displayName + (cand.coordinate.frameIsAssumed ? " (assumed)" : ""))
                        .font(.caption)
                        .foregroundStyle(cand.coordinate.frameIsAssumed ? .orange : .secondary)
                }

                Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 4) {
                    GridRow {
                        Text("RA:").font(.caption.bold()).foregroundStyle(.secondary)
                        Text("\(cand.coordinate.formattedRADecimalDegrees(fractionDigits: 6))°  (\(cand.coordinate.formattedHMS(fractionDigits: 2)))")
                            .font(.caption.monospaced())
                            .textSelection(.enabled)
                    }
                    GridRow {
                        Text("Dec:").font(.caption.bold()).foregroundStyle(.secondary)
                        Text("\(cand.coordinate.formattedDecDecimalDegrees(fractionDigits: 6))°  (\(cand.coordinate.formattedDMS(fractionDigits: 2)))")
                            .font(.caption.monospaced())
                            .textSelection(.enabled)
                    }
                    GridRow {
                        Text("URI:").font(.caption.bold()).foregroundStyle(.secondary)
                        if let uri = model.canonicalURIForResolved {
                            HStack(alignment: .center, spacing: 6) {
                                Button {
                                    model.openCanonicalURI(uri)
                                } label: {
                                    Text(uri)
                                        .font(.caption.monospaced())
                                        .multilineTextAlignment(.leading)
                                        .lineLimit(2)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                }
                                .buttonStyle(.link)
                                .help("Click to open \(uri)")
                                .accessibilityLabel("Open stellarium URI")
                                .contextMenu {
                                    Button("Open URI") { model.openCanonicalURI(uri) }
                                    Button("Copy URI") { model.copyURI(uri) }
                                }

                                Button("Copy") {
                                    model.copyURI(uri)
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.mini)
                                .accessibilityLabel("Copy stellarium URI")
                            }
                        } else {
                            Text("No v1 stellarium:// URI for \(cand.coordinate.frame.displayName)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }

                ForEach(cand.warnings, id: \.self) { w in
                    Label(w, systemImage: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
                ForEach(cand.assumptions, id: \.self) { a in
                    Text("• \(a)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(10)
            .background(RoundedRectangle(cornerRadius: 8).fill(Color(nsColor: .controlBackgroundColor)))
        } else if !model.ambiguousCandidates.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Label("Ambiguous Input — Choose Interpretation:", systemImage: "questionmark.circle.fill")
                    .font(.caption.bold())
                    .foregroundStyle(.orange)
                ForEach(Array(model.ambiguousCandidates.enumerated()), id: \.offset) { _, cand in
                    VStack(alignment: .leading, spacing: 4) {
                        Button {
                            model.selectCandidateAndGo(cand)
                        } label: {
                            HStack {
                                Text(cand.label)
                                    .font(.caption.bold())
                                Spacer()
                                Text(cand.coordinate.formattedSexagesimalPair())
                                    .font(.caption.monospaced())
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.vertical, 4)
                        }
                        .buttonStyle(.bordered)

                        if let uri = model.canonicalURI(for: cand) {
                            HStack(spacing: 6) {
                                Button {
                                    model.openCanonicalURI(uri)
                                } label: {
                                    Text(uri)
                                        .font(.caption2.monospaced())
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                }
                                .buttonStyle(.link)
                                .help("Click to open \(uri)")

                                Spacer(minLength: 4)

                                Button("Copy") {
                                    model.copyURI(uri)
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.mini)
                            }
                            .padding(.horizontal, 4)
                        }
                    }
                }
            }
            .padding(10)
            .background(RoundedRectangle(cornerRadius: 8).fill(Color.orange.opacity(0.08)))
        } else if let err = model.parseErrorMessage {
            Label(err, systemImage: "xmark.octagon.fill")
                .font(.caption)
                .foregroundStyle(.red)
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color.red.opacity(0.08)))
        } else {
            Text("Supports decimal degrees, HMS/DMS, colon, SIMBAD, named fields, JSON, CSV-JSON, FITS WCS, and prose.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var actionButtons: some View {
        HStack(spacing: 8) {
            Button("Paste & Go") {
                model.pasteAndGo(fromGlobalShortcut: false)
            }
            .accessibilityHint("Reads the clipboard once and navigates if unambiguous.")

            Menu("Copy") {
                Button("Copy Normalized Coordinates") { model.copyNormalizedCoordinates() }
                    .disabled(model.resolvedCandidate == nil)
                Button("Copy stellarium:// URI") { model.copyCanonicalURI() }
                    .disabled(model.canonicalURIForResolved == nil)
            }
            .disabled(model.resolvedCandidate == nil)

            Spacer()

            if model.isNavigating {
                Button("Cancel") {
                    model.cancelCurrentNavigation()
                }
                .keyboardShortcut(.cancelAction)
            } else {
                Button("Close") {
                    onDismiss()
                }
                .keyboardShortcut(.cancelAction)
            }

            Button("Go") {
                model.go()
            }
            .buttonStyle(.borderedProminent)
            .keyboardShortcut(.return, modifiers: [.command])
            .disabled(model.resolvedCandidate == nil || model.isNavigating)
        }
    }
}
