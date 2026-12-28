import AppKit
import NotiCore
import Observation
import QuartzCore
import SwiftUI

/// The status item with the template logo and the unread dot, and the panel under it (SPEC 7.2).
///
/// Rules this type keeps:
/// - A click on the item toggles the panel. The item's own mouse-down does not count as an outside click.
/// - A click outside the panel closes it. Clicks in its sheets, alerts and child windows do not.
/// - The panel opens on the screen of the status item, clamped to that screen's visible frame.
/// - Opening the panel syncs. So does waking from sleep (the app has no scene phase).
@MainActor
final class MenuBarController {
    static let panelSize = NSSize(width: 360, height: 480)
    private static let edgeMargin: CGFloat = 8
    private static let gapBelowItem: CGFloat = 4
    /// Wake happens before the network is back. A second sync a little later covers that gap.
    private static let retryAfterWake: Duration = .seconds(15)
    private static let panelOpenDuration: TimeInterval = 0.11
    private static let panelCloseDuration: TimeInterval = 0.09

    private let model: AppModel
    private let shell: MacShell
    private let statusItem: NSStatusItem
    private let unreadDot = UnreadDotView()
    private var panel: MenuBarPanel?
    private var isFadingOut = false
    private var fadeGeneration: UInt64 = 0
    private var localMouseMonitor: Any?
    private var globalMouseMonitor: Any?
    private var wakeObserver: NSObjectProtocol?
    private var resignObserver: NSObjectProtocol?
    private var dotTimer: Timer?

    /// Template logo for the menu bar. Only its alpha is used, so macOS tints it for light and dark menu bars.
    private static func makeLogoImage() -> NSImage {
        let logo = NotiLogoShape()
            .fill(Color.black)
            .aspectRatio(64.0 / 58.0, contentMode: .fit)
            .frame(width: 18, height: 18)
        let renderer = ImageRenderer(content: logo)
        renderer.scale = 2
        let image = renderer.nsImage ?? NSImage()
        image.size = NSSize(width: 18, height: 18)
        image.isTemplate = true
        return image
    }

    init(model: AppModel, shell: MacShell) {
        self.model = model
        self.shell = shell
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        configureButton()
        shell.closePanelAction = { [weak self] in self?.hidePanel() }
        observeUnreadLevel()
        observeWake()
        observeResignActive()
        updateStatusItem()
        // An unread alert stops counting after 24 h, and nothing else reports that moment.
        dotTimer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.updateStatusItem() }
        }
        dotTimer?.tolerance = 15
    }

    /// Removes the status item, monitors and observers. Called when the app terminates.
    func tearDown() {
        fadeGeneration &+= 1
        isFadingOut = false
        dotTimer?.invalidate()
        removeMouseMonitors()
        if let wakeObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver)
        }
        if let resignObserver {
            NotificationCenter.default.removeObserver(resignObserver)
        }
        panel?.close()
        NSStatusBar.system.removeStatusItem(statusItem)
    }

    // MARK: Status item

    private func configureButton() {
        guard let button = statusItem.button else { return }
        button.image = Self.makeLogoImage()
        button.imagePosition = .imageOnly
        button.toolTip = L10n.string("app.name")
        button.target = self
        button.action = #selector(statusItemClicked(_:))
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])

        // The dot is a subview, not part of the template image, so its colour survives tinting.
        button.addSubview(unreadDot)
        NSLayoutConstraint.activate([
            unreadDot.widthAnchor.constraint(equalToConstant: 6),
            unreadDot.heightAnchor.constraint(equalToConstant: 6),
            unreadDot.centerXAnchor.constraint(equalTo: button.centerXAnchor, constant: 7),
            unreadDot.centerYAnchor.constraint(equalTo: button.centerYAnchor, constant: 7),
        ])
    }

    /// Red or yellow dot for the highest unread level. Nothing for green or no unread alerts.
    private func updateStatusItem() {
        let level = model.highestUnreadLevel
        unreadDot.show(level)
        statusItem.button?.setAccessibilityLabel(Self.accessibilityLabel(for: level))
    }

    static func accessibilityLabel(for level: AlertLevel?) -> String {
        switch level {
        case .red: return L10n.string("a11y.menuBar.red")
        case .yellow: return L10n.string("a11y.menuBar.yellow")
        case .green, nil: return L10n.string("a11y.menuBar.none")
        }
    }

    /// Re-reads the unread level whenever the model reports a change to it.
    private func observeUnreadLevel() {
        withObservationTracking {
            _ = model.highestUnreadLevel
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                self?.updateStatusItem()
                self?.observeUnreadLevel()
            }
        }
    }

    @objc private func statusItemClicked(_ sender: Any?) {
        if isPanelVisible {
            hidePanel()
        } else {
            showPanel()
        }
    }

    // MARK: Panel

    var isPanelVisible: Bool {
        panel?.isVisible == true && !isFadingOut
    }

    /// Shows the panel under the status item and syncs. Also used for a notification tap on a channel.
    func showPanel() {
        fadeGeneration &+= 1
        let generation = fadeGeneration
        let wasVisible = panel?.isVisible == true
        isFadingOut = false

        let panel = panel ?? makePanel()
        self.panel = panel
        position(panel)

        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            panel.alphaValue = 1
            panel.makeKeyAndOrderFront(nil)
        } else {
            if !wasVisible {
                panel.alphaValue = 0
            }
            panel.makeKeyAndOrderFront(nil)
            NSAnimationContext.runAnimationGroup({ context in
                context.duration = Self.panelOpenDuration
                context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                panel.animator().alphaValue = 1
            }, completionHandler: { [weak self, weak panel] in
                Task { @MainActor in
                    guard let self, self.fadeGeneration == generation else { return }
                    panel?.alphaValue = 1
                }
            })
        }

        statusItem.button?.isHighlighted = true
        shell.panelVisibilityChanged(true)
        installMouseMonitors()
        Task { await model.refresh() }
    }

    func hidePanel() {
        guard let panel, panel.isVisible, !isFadingOut else { return }
        fadeGeneration &+= 1
        let generation = fadeGeneration
        statusItem.button?.isHighlighted = false
        removeMouseMonitors()
        // The views leave an open channel now. It would mark new events as read although nobody sees them.
        shell.panelVisibilityChanged(false)

        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            panel.orderOut(nil)
            panel.alphaValue = 1
            return
        }

        isFadingOut = true
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = Self.panelCloseDuration
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            panel.animator().alphaValue = 0
        }, completionHandler: { [weak self, weak panel] in
            Task { @MainActor in
                guard let self, self.fadeGeneration == generation else { return }
                self.isFadingOut = false
                panel?.orderOut(nil)
                panel?.alphaValue = 1
            }
        })
    }

    private func makePanel() -> MenuBarPanel {
        let panel = MenuBarPanel(size: Self.panelSize)
        panel.animationBehavior = .none
        let host = NSHostingView(
            rootView: MacRootView()
                .environment(model)
                .environment(shell)
                .preferredColorScheme(.dark)
        )
        // The panel fixes the size. The hosting view must not resize the window to its content.
        host.sizingOptions = []
        host.frame = NSRect(origin: .zero, size: Self.panelSize)
        panel.contentView = host
        panel.onCancel = { [weak self] in
            guard let self, self.shell.escapeHandler?() != true else { return }
            self.hidePanel()
        }
        return panel
    }

    /// Below the item, centred on it, on the item's screen. Clamped to the screen's visible frame on every edge.
    private func position(_ panel: NSPanel) {
        guard let button = statusItem.button, let buttonWindow = button.window else { return }
        let anchor = buttonWindow.convertToScreen(button.convert(button.bounds, to: nil))
        let size = Self.panelSize
        let area = (buttonWindow.screen ?? NSScreen.main)?.visibleFrame ?? anchor
        let x = min(
            max(anchor.midX - size.width / 2, area.minX + Self.edgeMargin),
            area.maxX - size.width - Self.edgeMargin
        )
        let y = max(
            min(anchor.minY, area.maxY) - Self.gapBelowItem - size.height,
            area.minY + Self.edgeMargin
        )
        panel.setFrame(NSRect(x: x, y: y, width: size.width, height: size.height), display: true)
    }

    // MARK: Closing

    private func installMouseMonitors() {
        removeMouseMonitors()
        let mask: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        // Global: events sent to other apps, so always outside the panel.
        globalMouseMonitor = NSEvent.addGlobalMonitorForEvents(matching: mask) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.panel?.attachedSheet == nil else { return }
                self.hidePanel()
            }
        }
        // Local: events sent to this app. Only the panel, its sheets and child windows, and the status item keep it open.
        localMouseMonitor = NSEvent.addLocalMonitorForEvents(matching: mask) { [weak self] event in
            MainActor.assumeIsolated { self?.handleLocalMouseDown(event) }
            return event
        }
    }

    private func removeMouseMonitors() {
        if let globalMouseMonitor {
            NSEvent.removeMonitor(globalMouseMonitor)
        }
        if let localMouseMonitor {
            NSEvent.removeMonitor(localMouseMonitor)
        }
        globalMouseMonitor = nil
        localMouseMonitor = nil
    }

    private func handleLocalMouseDown(_ event: NSEvent) {
        guard let panel, isPanelVisible, let window = event.window else { return }
        if window === panel || window === statusItem.button?.window { return }
        if window.sheetParent === panel { return }
        if panel.childWindows?.contains(where: { $0 === window }) == true { return }
        hidePanel()
    }

    /// Switching to another app closes the panel too, unless a sheet or alert is holding it open.
    private func observeResignActive() {
        resignObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didResignActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.panel?.attachedSheet == nil else { return }
                self.hidePanel()
            }
        }
    }

    // MARK: Sync on wake

    private func observeWake() {
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.syncAfterWake() }
        }
    }

    private func syncAfterWake() {
        Task { await model.refresh() }
        Task {
            try? await Task.sleep(for: Self.retryAfterWake)
            await model.refresh()
        }
    }
}

/// The unread dot, square like every status dot of the brand. A plain coloured view that never takes clicks, so the status item still receives them.
private final class UnreadDotView: NSView {
    private var currentLevel: AlertLevel?
    private var transitionGeneration: UInt64 = 0

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        // Without this the zero-sized frame turns into constraints that squeeze the status item's button.
        translatesAutoresizingMaskIntoConstraints = false
        wantsLayer = true
        isHidden = true
        setAccessibilityElement(false)
    }

    required init?(coder: NSCoder) {
        fatalError("UnreadDotView is created in code only")
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }

    func show(_ level: AlertLevel?) {
        guard level != currentLevel else { return }
        let previousLevel = currentLevel
        currentLevel = level
        transitionGeneration &+= 1
        let generation = transitionGeneration
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion

        guard let level else {
            if reduceMotion || isHidden {
                isHidden = true
                alphaValue = 1
                return
            }
            NSAnimationContext.runAnimationGroup({ context in
                context.duration = NotiMotion.stateDuration
                context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                animator().alphaValue = 0
            }, completionHandler: { [weak self] in
                Task { @MainActor in
                    guard let self, self.transitionGeneration == generation else { return }
                    self.isHidden = true
                    self.alphaValue = 1
                }
            })
            return
        }

        let targetColor = NSColor(NotiColor.level(level)).cgColor
        if previousLevel == nil {
            layer?.backgroundColor = targetColor
            if reduceMotion {
                alphaValue = 1
                isHidden = false
                return
            }
            if isHidden {
                alphaValue = 0
                isHidden = false
            }
            NSAnimationContext.runAnimationGroup({ context in
                context.duration = NotiMotion.stateDuration
                context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                animator().alphaValue = 1
            }, completionHandler: { [weak self] in
                Task { @MainActor in
                    guard let self, self.transitionGeneration == generation else { return }
                    self.alphaValue = 1
                }
            })
        } else {
            isHidden = false
            alphaValue = 1
            if reduceMotion {
                layer?.backgroundColor = targetColor
                return
            }
            let fromColor = layer?.presentation()?.backgroundColor ?? layer?.backgroundColor
            let animation = CABasicAnimation(keyPath: "backgroundColor")
            animation.fromValue = fromColor
            animation.toValue = targetColor
            animation.duration = NotiMotion.stateDuration
            animation.timingFunction = CAMediaTimingFunction(name: .easeOut)
            layer?.add(animation, forKey: "backgroundColor")
            layer?.backgroundColor = targetColor
        }
    }
}
