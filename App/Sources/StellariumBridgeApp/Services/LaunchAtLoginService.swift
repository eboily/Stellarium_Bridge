import Foundation
import ServiceManagement

@MainActor
public final class LaunchAtLoginService: ObservableObject {
    @Published public private(set) var isEnabled: Bool = false
    @Published public private(set) var statusError: String?

    public init() {
        refresh()
    }

    public func refresh() {
        let status = SMAppService.mainApp.status
        isEnabled = (status == .enabled)
    }

    public func setEnabled(_ enabled: Bool) {
        statusError = nil
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            refresh()
        } catch {
            statusError = "Launch-at-login requires running from a packaged .app bundle: \(error.localizedDescription)"
            refresh()
        }
    }
}
