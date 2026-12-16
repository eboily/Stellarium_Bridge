import Foundation
import CelestialCoordinates

public struct HistoryEntry: Identifiable, Codable, Sendable, Equatable {
    public let id: UUID
    public let timestamp: Date
    public let commandName: String
    public let summary: String
    public let coordinate: EquatorialCoordinate?
    public let canonicalURI: String

    public init(
        id: UUID = UUID(),
        timestamp: Date = Date(),
        commandName: String,
        summary: String,
        coordinate: EquatorialCoordinate?,
        canonicalURI: String
    ) {
        self.id = id
        self.timestamp = timestamp
        self.commandName = commandName
        self.summary = summary
        self.coordinate = coordinate
        self.canonicalURI = canonicalURI
    }
}

@MainActor
public final class HistoryStore: ObservableObject {
    @Published public private(set) var entries: [HistoryEntry] = []
    private let fileURL: URL?
    private let maxEntries: Int

    public init(fileURL: URL? = HistoryStore.defaultFileURL(), maxEntries: Int = 50) {
        self.fileURL = fileURL
        self.maxEntries = maxEntries
        load()
    }

    public static func defaultFileURL() -> URL? {
        guard let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            return nil
        }
        return appSupport
            .appendingPathComponent("StellariumBridge", isDirectory: true)
            .appendingPathComponent("history.json")
    }

    public func record(_ entry: HistoryEntry) {
        entries.removeAll { $0.canonicalURI == entry.canonicalURI }
        entries.insert(entry, at: 0)
        if entries.count > maxEntries {
            entries = Array(entries.prefix(maxEntries))
        }
        persist()
    }

    public func clear() {
        entries.removeAll()
        if let fileURL {
            try? FileManager.default.removeItem(at: fileURL)
        }
    }

    private func load() {
        guard let fileURL, let data = try? Data(contentsOf: fileURL) else { return }
        if let decoded = try? JSONDecoder().decode([HistoryEntry].self, from: data) {
            entries = decoded
        }
    }

    private func persist() {
        guard let fileURL else { return }
        let dir = fileURL.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(entries) {
            try? data.write(to: fileURL, options: [.atomic])
        }
    }
}
