import AppKit
import Foundation

public struct SchemeHandlerInfo: Sendable, Equatable {
    public let scheme: String
    public let handlerURL: URL?
    public let handlerBundleID: String?
    public let isSelf: Bool
}

@MainActor
public protocol StellariumLaunching {
    func isStellariumRunning(appPath: String) -> Bool
    func launchStellarium(at appPath: String, activate: Bool) async throws
    func activateStellariumIfRunning(appPath: String)
    func discoverInstalledStellariumBundles() -> [URL]
    func schemeHandlerDiagnostics(for scheme: String) -> SchemeHandlerInfo
}

@MainActor
public final class WorkspaceStellariumLauncher: StellariumLaunching {
    public init() {}

    public func isStellariumRunning(appPath: String) -> Bool {
        let targetBundleID = Bundle(url: URL(fileURLWithPath: appPath))?.bundleIdentifier ?? "org.stellarium.Stellarium"
        return NSWorkspace.shared.runningApplications.contains { app in
            app.bundleIdentifier == targetBundleID || app.bundleURL?.path == appPath
        }
    }

    public func launchStellarium(at appPath: String, activate: Bool) async throws {
        let url = URL(fileURLWithPath: appPath)
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw NSError(
                domain: "StellariumLauncher",
                code: 1,
                userInfo: [NSLocalizedDescriptionKey: "Stellarium.app was not found at '\(url.path)'. Select a valid installation in Preferences."]
            )
        }
        let config = NSWorkspace.OpenConfiguration()
        config.activates = activate
        _ = try await NSWorkspace.shared.openApplication(at: url, configuration: config)
    }

    public func activateStellariumIfRunning(appPath: String) {
        let targetBundleID = Bundle(url: URL(fileURLWithPath: appPath))?.bundleIdentifier ?? "org.stellarium.Stellarium"
        let runningApp = NSWorkspace.shared.runningApplications.first {
            $0.bundleIdentifier == targetBundleID || $0.bundleURL?.path == appPath
        }
        if let app = runningApp {
            app.unhide()
            app.activate(options: [.activateAllWindows])
        }

        let bundleURL = runningApp?.bundleURL ?? URL(fileURLWithPath: appPath)
        guard FileManager.default.fileExists(atPath: bundleURL.path) else { return }
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        NSWorkspace.shared.openApplication(at: bundleURL, configuration: config) { _, _ in }
    }

    public func discoverInstalledStellariumBundles() -> [URL] {
        var candidates: [URL] = []
        let standardPaths = [
            "/Applications/Stellarium.app",
            "\(NSHomeDirectory())/Applications/Stellarium.app"
        ]
        for path in standardPaths where FileManager.default.fileExists(atPath: path) {
            candidates.append(URL(fileURLWithPath: path))
        }
        if let appURLs = NSWorkspace.shared.urlsForApplications(toOpen: URL(fileURLWithPath: "/tmp/sample.ssc")) as [URL]? {
            for u in appURLs where u.lastPathComponent.lowercased().contains("stellarium") && !candidates.contains(u) {
                candidates.append(u)
            }
        }
        return candidates
    }

    public func schemeHandlerDiagnostics(for scheme: String) -> SchemeHandlerInfo {
        guard let probeURL = URL(string: "\(scheme)://launch") else {
            return SchemeHandlerInfo(scheme: scheme, handlerURL: nil, handlerBundleID: nil, isSelf: false)
        }
        let handlerURL = NSWorkspace.shared.urlForApplication(toOpen: probeURL)
        let handlerBundleID = handlerURL.flatMap { Bundle(url: $0)?.bundleIdentifier }
        let selfID = Bundle.main.bundleIdentifier
        let isSelf = (selfID != nil && handlerBundleID == selfID)
        return SchemeHandlerInfo(scheme: scheme, handlerURL: handlerURL, handlerBundleID: handlerBundleID, isSelf: isSelf)
    }
}
