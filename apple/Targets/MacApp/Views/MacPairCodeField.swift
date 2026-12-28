import AppKit
import NotiCore
import SwiftUI

// MARK: - Pair Code 8-Cell Control

/// Interactive 8-character pair-code input: one real `NSTextField` underneath for native keyboard,
/// paste, selection, and VoiceOver support, paired with `MacPairCodeCellsView` for sharp 4+4 cell rendering.
struct MacPairCodeField: View {
    @Binding var text: String
    @Binding var isFocused: Bool
    let hasError: Bool
    let isDisabled: Bool
    let onSubmit: () -> Void

    @State private var isAllSelected = false

    static func symbols(from formatted: String) -> [Character] {
        formatted.filter { $0 != "-" }
    }

    var body: some View {
        ZStack {
            MacPairCodeTextField(
                text: $text,
                isFocused: $isFocused,
                isAllSelected: $isAllSelected,
                isDisabled: isDisabled,
                accessibilityLabel: L10n.string("a11y.mac.pairCode"),
                onSubmit: onSubmit
            )
            .frame(maxWidth: .infinity, minHeight: MacPairCodeCellsView.height, maxHeight: MacPairCodeCellsView.height)

            MacPairCodeCellsView(
                symbols: Self.symbols(from: text),
                isFocused: isFocused,
                hasError: hasError,
                isDisabled: isDisabled,
                isAllSelected: isAllSelected
            )
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
        .frame(maxWidth: .infinity, minHeight: MacPairCodeCellsView.height, maxHeight: MacPairCodeCellsView.height)
    }
}

/// Pure visual representation of the 8-character pair code in two groups of 4.
/// Takes plain state values so every state can be rendered deterministically without a text field.
struct MacPairCodeCellsView: View {
    static let height: CGFloat = 48
    static let cellSpacing: CGFloat = NotiMetrics.spacingXS
    static let separatorWidth: CGFloat = 20

    let symbols: [Character]
    let isFocused: Bool
    let hasError: Bool
    let isDisabled: Bool
    var isAllSelected: Bool = false
    var animatesCaret: Bool = true

    @Environment(\.displayScale) private var displayScale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var activeIndex: Int? {
        guard isFocused, !isDisabled, !isAllSelected, symbols.count < 8 else { return nil }
        return symbols.count
    }

    private var isComplete: Bool {
        symbols.count >= 8
    }

    var body: some View {
        let hairline = NotiMetrics.hairline(for: displayScale)

        HStack(spacing: 0) {
            cellGroup(range: 0..<4, hairline: hairline)
            separator
            cellGroup(range: 4..<8, hairline: hairline)
        }
        .frame(maxWidth: .infinity, minHeight: Self.height, maxHeight: Self.height)
        .animation(NotiMotion.state(reduceMotion: reduceMotion), value: isFocused)
        .animation(NotiMotion.state(reduceMotion: reduceMotion), value: hasError)
        .animation(NotiMotion.state(reduceMotion: reduceMotion), value: isDisabled)
        .animation(NotiMotion.state(reduceMotion: reduceMotion), value: symbols.count)
        .animation(NotiMotion.state(reduceMotion: reduceMotion), value: isAllSelected)
    }

    private func cellGroup(range: Range<Int>, hairline: CGFloat) -> some View {
        HStack(spacing: Self.cellSpacing) {
            ForEach(range, id: \.self) { index in
                cell(at: index, hairline: hairline)
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func cell(at index: Int, hairline: CGFloat) -> some View {
        let symbol: Character? = index < symbols.count ? symbols[index] : nil
        let isActive = activeIndex == index
        let isSelected = isFocused && !isDisabled && isAllSelected && symbol != nil

        let fill: Color = {
            if isDisabled { return NotiColor.bgElevated }
            if isActive || isSelected { return NotiColor.bgSurfaceActive }
            return NotiColor.bgPrimary
        }()

        let border: Color = {
            if isDisabled { return NotiColor.borderSubtle }
            if hasError { return NotiColor.statusRed }
            if isSelected { return NotiColor.textPrimary }
            if isFocused {
                if isComplete || isActive { return NotiColor.textPrimary }
                return symbol != nil ? NotiColor.borderActive : NotiColor.borderSubtle
            }
            if symbols.isEmpty {
                return NotiColor.borderActive
            }
            return symbol != nil ? NotiColor.borderActive : NotiColor.borderSubtle
        }()

        let textColor: Color = isDisabled ? NotiColor.textSecondary : NotiColor.textPrimary
        let caretColor: Color = hasError ? NotiColor.statusRed : NotiColor.textPrimary

        return ZStack {
            Rectangle()
                .fill(fill)

            if let symbol {
                Text(String(symbol))
                    .font(.custom(NotiFonts.jetBrainsMonoBold, size: 22).monospacedDigit())
                    .foregroundStyle(textColor)
                    .lineLimit(1)
            } else if isActive {
                MacPairCodeCaret(
                    color: caretColor,
                    animates: animatesCaret && !reduceMotion
                )
            }
        }
        .frame(maxWidth: .infinity, minHeight: Self.height, maxHeight: Self.height)
        .overlay(Rectangle().strokeBorder(border, lineWidth: hairline))
    }

    private var separator: some View {
        let color: Color = {
            if isDisabled { return NotiColor.borderSubtle }
            if hasError { return NotiColor.statusRed }
            if symbols.count > 4 { return NotiColor.textSecondary }
            return NotiColor.textMuted
        }()

        return Rectangle()
            .fill(color)
            .frame(width: 8, height: 1)
            .frame(width: Self.separatorWidth, height: Self.height)
    }
}

private struct MacPairCodeCaret: View {
    let color: Color
    let animates: Bool

    @State private var startedAt = Date()

    var body: some View {
        if animates {
            TimelineView(.periodic(from: .now, by: 0.55)) { context in
                let step = Int(max(0, context.date.timeIntervalSince(startedAt)) / 0.55)
                bar.opacity(step.isMultiple(of: 2) ? 1 : 0)
            }
        } else {
            bar
        }
    }

    private var bar: some View {
        Rectangle()
            .fill(color)
            .frame(width: 1, height: 22)
    }
}

/// Invisible native `NSTextField` backing `MacPairCodeField`.
/// The insertion point is always at the end, or the whole code is selected;
/// the cells draw both cases, so what is shown never disagrees with the real text.
private struct MacPairCodeTextField: NSViewRepresentable {
    @Binding var text: String
    @Binding var isFocused: Bool
    @Binding var isAllSelected: Bool
    let isDisabled: Bool
    let accessibilityLabel: String
    let onSubmit: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeNSView(context: Context) -> PairCodeNSTextField {
        let field = PairCodeNSTextField()
        field.delegate = context.coordinator
        field.onFocus = { [weak coordinator = context.coordinator] editor in coordinator?.didFocus(editor) }
        field.stringValue = text
        field.isEnabled = !isDisabled
        field.isEditable = !isDisabled
        field.isSelectable = !isDisabled
        // Invisible as a whole, with its editor, caret and selection. It still takes clicks, keys and VoiceOver.
        field.alphaValue = 0
        field.isBordered = false
        field.isBezeled = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.placeholderString = nil
        field.font = .monospacedSystemFont(ofSize: 22, weight: .bold)
        field.usesSingleLineMode = true
        field.lineBreakMode = .byClipping
        field.cell?.isScrollable = true
        field.setAccessibilityIdentifier("mac.pair.code")
        field.setAccessibilityLabel(accessibilityLabel)
        // VoiceOver reads the cell, not the control.
        field.cell?.setAccessibilityIdentifier("mac.pair.code")
        field.cell?.setAccessibilityLabel(accessibilityLabel)
        return field
    }

    func updateNSView(_ nsView: PairCodeNSTextField, context: Context) {
        let coordinator = context.coordinator
        coordinator.parent = self

        let enabled = !isDisabled
        if nsView.isEnabled != enabled {
            // Disabling a field drops its editor without an end-editing callback, so end it first. `isFocused` stays
            // as it is: the field takes the focus back when it is enabled again (a refused code).
            if !enabled, nsView.currentEditor() != nil {
                coordinator.isDisabling = true
                nsView.window?.makeFirstResponder(nil)
                coordinator.isDisabling = false
            }
            nsView.isEnabled = enabled
            nsView.isEditable = enabled
            nsView.isSelectable = enabled
        }

        if nsView.stringValue != text {
            nsView.stringValue = text
            if let editor = nsView.currentEditor() as? NSTextView {
                coordinator.snapToEnd(editor)
            }
        }

        // Acts only when the request changes: during a blur `isFocused` is still true for a moment, and an update that
        // comes then must not take the focus back.
        let wantsFocus = isFocused && enabled && nsView.window != nil
        let isEditing = nsView.currentEditor() != nil
        if wantsFocus, !coordinator.lastAppliedFocus, !isEditing {
            nsView.window?.makeFirstResponder(nsView)
        } else if !wantsFocus, coordinator.lastAppliedFocus, isEditing {
            nsView.window?.makeFirstResponder(nil)
        }
        coordinator.lastAppliedFocus = wantsFocus
    }

    /// The whole height of the cells takes clicks, not only the height of one text line.
    func sizeThatFits(_ proposal: ProposedViewSize, nsView: PairCodeNSTextField, context: Context) -> CGSize? {
        CGSize(width: proposal.width ?? nsView.intrinsicContentSize.width, height: MacPairCodeCellsView.height)
    }

    static func dismantleNSView(_ nsView: PairCodeNSTextField, coordinator: Coordinator) {
        coordinator.restoreEditorIfNeeded()
    }

    @MainActor
    final class Coordinator: NSObject, NSTextFieldDelegate {
        var parent: MacPairCodeTextField
        var lastAppliedFocus = false
        var isDisabling = false

        private var isAdjustingSelection = false
        private weak var observedEditor: NSTextView?
        private var savedAllowsUndo = true

        init(parent: MacPairCodeTextField) {
            self.parent = parent
        }

        /// Called on focus. `controlTextDidBeginEditing` comes only with the first edit, too late to mark the cell.
        func didFocus(_ editor: NSTextView) {
            attachEditor(editor)
            syncSelection(editor)
            setFocused(true)
        }

        func controlTextDidEndEditing(_ obj: Notification) {
            restoreEditorIfNeeded()
            setAllSelected(false)
            if !isDisabling {
                setFocused(false)
            }
        }

        func controlTextDidChange(_ obj: Notification) {
            guard let field = obj.object as? NSTextField else { return }
            let formatted = MacPairCodeFormatter.format(field.stringValue)

            if field.stringValue != formatted {
                field.stringValue = formatted
            }
            if parent.text != formatted {
                parent.text = formatted
            }
            if let editor = field.currentEditor() as? NSTextView {
                snapToEnd(editor)
            }
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
            guard commandSelector == #selector(NSResponder.insertNewline(_:)) else { return false }
            parent.onSubmit()
            return true
        }

        private func attachEditor(_ editor: NSTextView) {
            if observedEditor !== editor {
                restoreEditorIfNeeded()
                observedEditor = editor
                savedAllowsUndo = editor.allowsUndo
                NotificationCenter.default.addObserver(
                    self,
                    selector: #selector(selectionDidChange(_:)),
                    name: NSTextView.didChangeSelectionNotification,
                    object: editor
                )
            }
            // Reformatting replaces the whole text, so recorded undo ranges would not match it.
            editor.allowsUndo = false
        }

        func restoreEditorIfNeeded() {
            guard let editor = observedEditor else { return }
            NotificationCenter.default.removeObserver(
                self,
                name: NSTextView.didChangeSelectionNotification,
                object: editor
            )
            editor.allowsUndo = savedAllowsUndo
            observedEditor = nil
        }

        @objc private func selectionDidChange(_ notification: Notification) {
            guard let editor = notification.object as? NSTextView, !isAdjustingSelection else { return }
            syncSelection(editor)
        }

        /// Keeps a selection of the whole code, however it was made. Anything else becomes a caret at the end.
        private func syncSelection(_ editor: NSTextView) {
            let length = (editor.string as NSString).length
            if length > 0, editor.selectedRange() == NSRange(location: 0, length: length) {
                setAllSelected(true)
            } else {
                snapToEnd(editor)
            }
        }

        func snapToEnd(_ editor: NSTextView) {
            setAllSelected(false)
            let end = NSRange(location: (editor.string as NSString).length, length: 0)
            guard editor.selectedRange() != end else { return }
            isAdjustingSelection = true
            editor.selectedRange = end
            isAdjustingSelection = false
        }

        func setFocused(_ value: Bool) {
            let binding = parent.$isFocused
            DispatchQueue.main.async {
                if binding.wrappedValue != value { binding.wrappedValue = value }
            }
        }

        func setAllSelected(_ value: Bool) {
            let binding = parent.$isAllSelected
            DispatchQueue.main.async {
                if binding.wrappedValue != value { binding.wrappedValue = value }
            }
        }
    }
}

/// Reports focus as soon as the field editor exists.
private final class PairCodeNSTextField: NSTextField {
    var onFocus: ((NSTextView) -> Void)?

    override func becomeFirstResponder() -> Bool {
        let accepted = super.becomeFirstResponder()
        if accepted, let editor = currentEditor() as? NSTextView {
            onFocus?(editor)
        }
        return accepted
    }
}
