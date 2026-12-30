import ServiceManagement

@MainActor
enum LoginItem {
    static var isEnabled: Bool { SMAppService.mainApp.status == .enabled }

    /// Called by the uninstaller while the signed bundle still exists.
    static func unregisterForRemoval() throws {
        let service = SMAppService.mainApp
        if service.status == .enabled || service.status == .requiresApproval {
            try service.unregister()
        }
    }

    /// returns the resulting state (unchanged when registration fails, e.g. outside an app bundle).
    @discardableResult
    static func set(_ on: Bool) -> Bool {
        do {
            if on {
                if SMAppService.mainApp.status != .enabled { try SMAppService.mainApp.register() }
            } else if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            AppLog.app.error("Login item change failed: \(error.localizedDescription, privacy: .public)")
        }
        return isEnabled
    }
}
