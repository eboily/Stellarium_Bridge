import Foundation
import Carbon
import CelestialCoordinates
import StellariumClient

/// Policy for handling inbound custom URI commands (`stellarium://` / `stellarium-bridge://`).
public enum URICommandPolicy: String, Sendable, Codable, CaseIterable {
    case allow
    case confirm
    case deny

    public var displayName: String {
        switch self {
        case .allow: return "Allow automatically"
        case .confirm: return "Ask for confirmation"
        case .deny: return "Deny"
        }
    }
}

/// Configurable global hotkey definition (Carbon virtual key code + Carbon modifier mask).
public struct HotKeyShortcut: Sendable, Codable, Equatable {
    public var enabled: Bool
    public var keyCode: UInt32
    public var carbonModifiers: UInt32

    public static let defaultShortcut = HotKeyShortcut(
        enabled: true,
        keyCode: UInt32(kVK_ANSI_G),
        carbonModifiers: UInt32(cmdKey | shiftKey)
    )

    public init(enabled: Bool, keyCode: UInt32, carbonModifiers: UInt32) {
        self.enabled = enabled
        self.keyCode = keyCode
        self.carbonModifiers = carbonModifiers
    }

    public var displayString: String {
        guard enabled else { return "Disabled" }
        var parts = ""
        if (carbonModifiers & UInt32(controlKey)) != 0 { parts += "⌃" }
        if (carbonModifiers & UInt32(optionKey)) != 0 { parts += "⌥" }
        if (carbonModifiers & UInt32(shiftKey)) != 0 { parts += "⇧" }
        if (carbonModifiers & UInt32(cmdKey)) != 0 { parts += "⌘" }
        parts += Self.keyName(for: keyCode)
        return parts
    }

    public static func keyName(for keyCode: UInt32) -> String {
        switch Int(keyCode) {
        case kVK_ANSI_A: return "A"
        case kVK_ANSI_B: return "B"
        case kVK_ANSI_C: return "C"
        case kVK_ANSI_D: return "D"
        case kVK_ANSI_E: return "E"
        case kVK_ANSI_F: return "F"
        case kVK_ANSI_G: return "G"
        case kVK_ANSI_H: return "H"
        case kVK_ANSI_I: return "I"
        case kVK_ANSI_J: return "J"
        case kVK_ANSI_K: return "K"
        case kVK_ANSI_L: return "L"
        case kVK_ANSI_M: return "M"
        case kVK_ANSI_N: return "N"
        case kVK_ANSI_O: return "O"
        case kVK_ANSI_P: return "P"
        case kVK_ANSI_Q: return "Q"
        case kVK_ANSI_R: return "R"
        case kVK_ANSI_S: return "S"
        case kVK_ANSI_T: return "T"
        case kVK_ANSI_U: return "U"
        case kVK_ANSI_V: return "V"
        case kVK_ANSI_W: return "W"
        case kVK_ANSI_X: return "X"
        case kVK_ANSI_Y: return "Y"
        case kVK_ANSI_Z: return "Z"
        case kVK_Space: return "Space"
        case kVK_Return: return "↩"
        default: return "Key(\(keyCode))"
        }
    }
}

/// Persistent user preferences stored in `UserDefaults` (credentials are stored separately in Keychain).
@MainActor
public final class PreferencesStore: ObservableObject {
    private let defaults: UserDefaults

    @Published public var host: String { didSet { defaults.set(host, forKey: Keys.host) } }
    @Published public var port: Int { didSet { defaults.set(port, forKey: Keys.port) } }
    @Published public var stellariumAppPath: String { didSet { defaults.set(stellariumAppPath, forKey: Keys.stellariumAppPath) } }
    @Published public var defaultFrame: ReferenceFrame { didSet { defaults.set(defaultFrame.rawValue, forKey: Keys.defaultFrame) } }
    @Published public var unlabeledRAPolicy: UnlabeledDecimalRAPolicy { didSet { defaults.set(unlabeledRAPolicy.rawValue, forKey: Keys.unlabeledRAPolicy) } }
    @Published public var movementMode: MovementMode { didSet { defaults.set(movementMode.rawValue, forKey: Keys.movementMode) } }
    @Published public var applyDefaultFOV: Bool { didSet { defaults.set(applyDefaultFOV, forKey: Keys.applyDefaultFOV) } }
    @Published public var defaultFOVDegrees: Double { didSet { defaults.set(defaultFOVDegrees, forKey: Keys.defaultFOVDegrees) } }
    @Published public var autoLaunch: Bool { didSet { defaults.set(autoLaunch, forKey: Keys.autoLaunch) } }
    @Published public var autoExecuteOnShortcut: Bool { didSet { defaults.set(autoExecuteOnShortcut, forKey: Keys.autoExecuteOnShortcut) } }
    @Published public var verifyPointing: Bool { didSet { defaults.set(verifyPointing, forKey: Keys.verifyPointing) } }
    @Published public var bringStellariumToFront: Bool { didSet { defaults.set(bringStellariumToFront, forKey: Keys.bringStellariumToFront) } }
    @Published public var showDockIcon: Bool { didSet { defaults.set(showDockIcon, forKey: Keys.showDockIcon) } }
    @Published public var showWelcomeOnStartup: Bool { didSet { defaults.set(showWelcomeOnStartup, forKey: Keys.showWelcomeOnStartup) } }
    @Published public var historyEnabled: Bool { didSet { defaults.set(historyEnabled, forKey: Keys.historyEnabled) } }
    @Published public var hotKeyShortcut: HotKeyShortcut { didSet { saveCodable(hotKeyShortcut, key: Keys.hotKeyShortcut) } }
    @Published public var uriPolicies: [String: URICommandPolicy] { didSet { saveCodable(uriPolicies, key: Keys.uriPolicies) } }

    public static let defaultURIPolicies: [String: URICommandPolicy] = [
        "goto": .allow,
        "object": .allow,
        "launch": .allow,
        "time": .confirm,
        "location": .confirm,
        "paste": .confirm
    ]

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.host = defaults.string(forKey: Keys.host) ?? "127.0.0.1"
        let savedPort = defaults.integer(forKey: Keys.port)
        self.port = (1...65535).contains(savedPort) ? savedPort : 8090
        self.stellariumAppPath = defaults.string(forKey: Keys.stellariumAppPath) ?? "/Applications/Stellarium.app"
        self.defaultFrame = defaults.string(forKey: Keys.defaultFrame).flatMap(ReferenceFrame.init(rawValue:)) ?? .fk5J2000
        self.unlabeledRAPolicy = defaults.string(forKey: Keys.unlabeledRAPolicy).flatMap(UnlabeledDecimalRAPolicy.init(rawValue:)) ?? .ambiguous
        self.movementMode = defaults.string(forKey: Keys.movementMode).flatMap(MovementMode.init(rawValue:)) ?? .smoothFocus
        self.applyDefaultFOV = defaults.object(forKey: Keys.applyDefaultFOV) as? Bool ?? false
        let savedFOV = defaults.double(forKey: Keys.defaultFOVDegrees)
        self.defaultFOVDegrees = (savedFOV > 0 && savedFOV <= 235) ? savedFOV : 2.0
        self.autoLaunch = defaults.object(forKey: Keys.autoLaunch) as? Bool ?? true
        self.autoExecuteOnShortcut = defaults.object(forKey: Keys.autoExecuteOnShortcut) as? Bool ?? true
        self.verifyPointing = defaults.object(forKey: Keys.verifyPointing) as? Bool ?? true
        self.bringStellariumToFront = defaults.object(forKey: Keys.bringStellariumToFront) as? Bool ?? false
        self.showDockIcon = defaults.object(forKey: Keys.showDockIcon) as? Bool ?? false
        self.showWelcomeOnStartup = defaults.object(forKey: Keys.showWelcomeOnStartup) as? Bool ?? true
        self.historyEnabled = defaults.object(forKey: Keys.historyEnabled) as? Bool ?? true
        self.hotKeyShortcut = Self.loadCodable(HotKeyShortcut.self, from: defaults, key: Keys.hotKeyShortcut) ?? .defaultShortcut
        self.uriPolicies = Self.loadCodable([String: URICommandPolicy].self, from: defaults, key: Keys.uriPolicies) ?? Self.defaultURIPolicies
    }

    public func policy(for commandName: String) -> URICommandPolicy {
        uriPolicies[commandName] ?? .confirm
    }

    public func setPolicy(_ policy: URICommandPolicy, for commandName: String) {
        uriPolicies[commandName] = policy
    }

    private func saveCodable<T: Encodable>(_ value: T, key: String) {
        if let data = try? JSONEncoder().encode(value) {
            defaults.set(data, forKey: key)
        }
    }

    private static func loadCodable<T: Decodable>(_ type: T.Type, from defaults: UserDefaults, key: String) -> T? {
        guard let data = defaults.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }

    private enum Keys {
        static let host = "sb.host"
        static let port = "sb.port"
        static let stellariumAppPath = "sb.stellariumAppPath"
        static let defaultFrame = "sb.defaultFrame"
        static let unlabeledRAPolicy = "sb.unlabeledRAPolicy"
        static let movementMode = "sb.movementMode"
        static let applyDefaultFOV = "sb.applyDefaultFOV"
        static let defaultFOVDegrees = "sb.defaultFOVDegrees"
        static let autoLaunch = "sb.autoLaunch"
        static let autoExecuteOnShortcut = "sb.autoExecuteOnShortcut"
        static let verifyPointing = "sb.verifyPointing"
        static let bringStellariumToFront = "sb.bringStellariumToFront"
        static let showDockIcon = "sb.showDockIcon"
        static let showWelcomeOnStartup = "sb.showWelcomeOnStartup"
        static let historyEnabled = "sb.historyEnabled"
        static let hotKeyShortcut = "sb.hotKeyShortcut"
        static let uriPolicies = "sb.uriPolicies"
    }
}
