import AppKit
import Foundation

@MainActor
public protocol ClipboardAccessing {
    func readString() -> String?
    func writeString(_ text: String)
}

/// Single-read clipboard wrapper around `NSPasteboard.general`. Never polls in the background.
@MainActor
public final class SystemClipboardService: ClipboardAccessing {
    public init() {}

    public func readString() -> String? {
        NSPasteboard.general.string(forType: .string)
    }

    public func writeString(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }
}
