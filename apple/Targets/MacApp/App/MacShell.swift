import AppKit
import NotiCore
import Observation
import ServiceManagement

/// What the menu bar panel can ask of the Mac shell: close the panel, launch at login, quit.
/// Views read it from `@Environment(MacShell.self)`. `MacAppDelegate` creates it and injects it next to `AppModel`.
@MainActor
@Observable
final class MacShell {
    @ObservationIgnored private let model: AppModel
    /// Set by `MenuBarController`, which owns the panel. Nil until the status item exists.
    @ObservationIgnored var closePanelAction: (() -> Void)?

    /// Whether the panel is on screen. Views leave a channel when it closes, so that nobody "reads" alerts unseen.
    private(set) var isPanelOpen = false

    /// What Esc does inside the panel. Returns true when a view used it (one step back), false to close the panel.
    @ObservationIgnored var escapeHandler: (() -> Bool)?

    /// Whether the system starts Noti at login (`SMAppService.mainApp` reports `.enabled`).
    private(set) var isLaunchAtLoginEnabled: Bool

    init(model: AppModel) {
        self.model = model
        self.isLaunchAtLoginEnabled = SMAppService.mainApp.status == .enabled
    }

    /// Launch at login through `SMAppService.mainApp`. A failure sets `model.errorMessage`. The value always
    /// follows what the system reports afterwards.
    var launchAtLogin: Bool {
        get { isLaunchAtLoginEnabled }
        set { setLaunchAtLogin(newValue) }
    }

    func panelVisibilityChanged(_ isOpen: Bool) {
        isPanelOpen = isOpen
    }

    /// Hides the menu bar panel. Same as Esc or a click outside.
    func closePanel() {
        closePanelAction?()
    }

    /// Quits Noti. `applicationWillTerminate` removes the status item.
    func quit() {
        NSApp.terminate(nil)
    }

    private func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            model.errorMessage = L10n.string("error.launchAtLogin")
        }
        isLaunchAtLoginEnabled = SMAppService.mainApp.status == .enabled
    }
}
