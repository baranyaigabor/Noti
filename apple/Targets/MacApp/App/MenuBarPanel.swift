import AppKit

/// The square, borderless panel under the status item (SPEC 7.2). It has no title bar and no popover arrow,
/// and it can become key, so text fields take keyboard input. It never becomes main.
@MainActor
final class MenuBarPanel: NSPanel {
    /// Esc, when no sheet is attached and no text is being composed. Set by `MenuBarController`.
    var onCancel: (() -> Void)?

    init(size: NSSize) {
        super.init(
            contentRect: NSRect(origin: .zero, size: size),
            // Non-activating: the panel takes keyboard input while the user's app stays active, and focus returns to it on close.
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        isReleasedWhenClosed = false
        isOpaque = true
        backgroundColor = .black
        hasShadow = true
        isFloatingPanel = true
        becomesKeyOnlyIfNeeded = false
        hidesOnDeactivate = false
        isMovable = false
        animationBehavior = .utilityWindow
        level = .popUpMenu
        // Shows over full screen apps and on every Space.
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        // There is no title bar, so VoiceOver needs a name for the window.
        setAccessibilityTitle("Noti")
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    /// Esc closes the panel. It does not, while a sheet or an alert is attached (Esc dismisses that instead),
    /// and not while an input method is composing text (Esc cancels the composition).
    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, event.keyCode == 53, attachedSheet == nil, !isComposingText {
            onCancel?()
            return
        }
        super.sendEvent(event)
    }

    private var isComposingText: Bool {
        (firstResponder as? NSTextInputClient)?.hasMarkedText() ?? false
    }
}
