import Foundation
import Carbon

/// Global hotkey manager backed by Carbon `RegisterEventHotKey`, avoiding Accessibility / Input Monitoring permissions.
@MainActor
public final class CarbonHotKeyService {
    private var hotKeyRef: EventHotKeyRef?
    private var eventHandlerRef: EventHandlerRef?
    private var callback: (@MainActor () -> Void)?

    public private(set) var lastRegistrationError: String?

    public init() {}

    public func register(shortcut: HotKeyShortcut, handler: @escaping @MainActor () -> Void) {
        unregister()
        self.callback = handler
        lastRegistrationError = nil

        guard shortcut.enabled else { return }

        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )

        let selfPtr = Unmanaged.passUnretained(self).toOpaque()
        let installStatus = InstallEventHandler(
            GetApplicationEventTarget(),
            { _, _, userData in
                guard let userData else { return noErr }
                let service = Unmanaged<CarbonHotKeyService>.fromOpaque(userData).takeUnretainedValue()
                Task { @MainActor in
                    service.callback?()
                }
                return noErr
            },
            1,
            &eventType,
            selfPtr,
            &eventHandlerRef
        )

        guard installStatus == noErr else {
            lastRegistrationError = "Failed to install hotkey event handler (OSStatus \(installStatus))."
            return
        }

        let hotKeyID = EventHotKeyID(signature: 0x5354_4252, id: 1) // 'STBR'
        let regStatus = RegisterEventHotKey(
            shortcut.keyCode,
            shortcut.carbonModifiers,
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &hotKeyRef
        )

        if regStatus != noErr {
            lastRegistrationError = "Shortcut \(shortcut.displayString) is already claimed by another app (OSStatus \(regStatus))."
            unregister()
        }
    }

    public func unregister() {
        if let hotKeyRef {
            UnregisterEventHotKey(hotKeyRef)
            self.hotKeyRef = nil
        }
        if let eventHandlerRef {
            RemoveEventHandler(eventHandlerRef)
            self.eventHandlerRef = nil
        }
    }
}
