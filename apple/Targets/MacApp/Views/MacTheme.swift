import NotiCore
import SwiftUI

// Mac-specific pointer-sized controls (28 pt targets), sharp focus rings, and pair-code input formatting.

// MARK: - Pair Code Input Formatter

enum MacPairCodeFormatter {
    private static let allowedSymbols: Set<Character> = Set("0123456789ABCDEFGHJKMNPQRSTVWXYZ")

    /// Formats typed or pasted text into uppercase Crockford base32 with an automatic dash (`XXXX-XXXX`).
    /// Maps `O` -> `0` and `I`/`L` -> `1`, strips spaces/dashes/other punctuation, and caps at 8 symbols.
    static func format(_ raw: String) -> String {
        var symbols = ""
        for character in raw.uppercased() {
            let mapped: Character? = switch character {
            case "O": "0"
            case "I", "L": "1"
            case let c where allowedSymbols.contains(c): c
            default: nil
            }
            if let mapped {
                symbols.append(mapped)
                if symbols.count == 8 { break }
            }
        }
        if symbols.count > 4 {
            let splitIndex = symbols.index(symbols.startIndex, offsetBy: 4)
            return "\(symbols[..<splitIndex])-\(symbols[splitIndex...])"
        }
        return symbols
    }
}

// MARK: - Pointer-Sized Mac Button Styles

struct NotiMacPrimaryButtonStyle: ButtonStyle {
    var chamfer: CGFloat = NotiMetrics.chamfer
    var fullWidth: Bool = true
    var height: CGFloat = 32

    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.displayScale) private var displayScale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovered = false

    func makeBody(configuration: Configuration) -> some View {
        let shape = ChamferedShape(chamfer: chamfer)
        let hairline = NotiMetrics.hairline(for: displayScale)
        let isPressed = configuration.isPressed && isEnabled

        let background: Color = {
            if !isEnabled { return NotiColor.borderSubtle }
            if isPressed { return NotiColor.bgSurfaceActive }
            return isHovered ? Color.white.opacity(0.9) : NotiColor.actionPrimaryBg
        }()

        let foreground: Color = {
            if !isEnabled { return NotiColor.textMuted }
            return isPressed ? NotiColor.textPrimary : NotiColor.actionPrimaryFg
        }()

        let border: Color = {
            if !isEnabled { return NotiColor.borderSubtle }
            return isPressed ? NotiColor.borderActive : NotiColor.actionPrimaryBg
        }()

        return configuration.label
            .font(.custom(NotiFonts.chakraPetchBold, size: 12))
            .tracking(NotiTracking.button)
            .textCase(.uppercase)
            .foregroundStyle(foreground)
            .padding(.horizontal, NotiMetrics.spacingMD)
            .frame(minWidth: NotiMetrics.macHitTarget, maxWidth: fullWidth ? .infinity : nil, minHeight: height)
            .background(shape.fill(background))
            .overlay(shape.strokeBorder(border, lineWidth: hairline))
            .contentShape(shape)
            .onHover { hovering in isHovered = hovering }
            .animation(NotiMotion.press(reduceMotion: reduceMotion), value: isPressed)
            .animation(NotiMotion.press(reduceMotion: reduceMotion), value: isHovered)
    }
}

struct NotiMacOutlinedButtonStyle: ButtonStyle {
    var accent: Color = NotiColor.textPrimary
    var borderColor: Color = NotiColor.borderSubtle
    var fullWidth: Bool = false
    var height: CGFloat = NotiMetrics.macHitTarget

    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.displayScale) private var displayScale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovered = false

    func makeBody(configuration: Configuration) -> some View {
        let hairline = NotiMetrics.hairline(for: displayScale)
        let isPressed = configuration.isPressed && isEnabled

        let background: Color = {
            if isPressed || isHovered { return NotiColor.bgSurfaceActive }
            return NotiColor.bgElevated
        }()

        let foreground = isEnabled ? accent : NotiColor.textMuted
        let stroke: Color = {
            if !isEnabled { return NotiColor.borderSubtle }
            if isPressed || isHovered { return borderColor == NotiColor.borderSubtle ? NotiColor.borderActive : borderColor }
            return borderColor
        }()

        return configuration.label
            .font(.custom(NotiFonts.chakraPetchBold, size: 11))
            .tracking(NotiTracking.badge)
            .textCase(.uppercase)
            .foregroundStyle(foreground)
            .padding(.horizontal, NotiMetrics.spacingSM)
            .frame(minWidth: NotiMetrics.macHitTarget, maxWidth: fullWidth ? .infinity : nil, minHeight: height)
            .background(Rectangle().fill(background))
            .overlay(Rectangle().strokeBorder(stroke, lineWidth: hairline))
            .contentShape(Rectangle())
            .onHover { hovering in isHovered = hovering }
            .animation(NotiMotion.press(reduceMotion: reduceMotion), value: isPressed)
            .animation(NotiMotion.press(reduceMotion: reduceMotion), value: isHovered)
    }
}

struct NotiMacChipButtonStyle: ButtonStyle {
    var isSelected: Bool
    var accent: Color = NotiColor.statusYellow

    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.displayScale) private var displayScale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovered = false

    func makeBody(configuration: Configuration) -> some View {
        let hairline = NotiMetrics.hairline(for: displayScale)
        let isPressed = configuration.isPressed && isEnabled

        let background: Color = {
            if isPressed { return NotiColor.bgSurfaceActive }
            if isSelected { return accent.opacity(NotiMetrics.badgeBackgroundOpacity) }
            return isHovered ? NotiColor.bgSurfaceActive : NotiColor.bgElevated
        }()

        let foreground: Color = {
            if !isEnabled { return NotiColor.textMuted }
            if isSelected { return accent }
            return isHovered ? NotiColor.textPrimary : NotiColor.textSecondary
        }()

        let stroke: Color = {
            if !isEnabled { return NotiColor.borderSubtle }
            if isSelected { return accent }
            return (isPressed || isHovered) ? NotiColor.borderActive : NotiColor.borderSubtle
        }()

        return configuration.label
            .notiBadgeTextStyle()
            .foregroundStyle(foreground)
            .padding(.horizontal, 10)
            .frame(minWidth: NotiMetrics.macHitTarget, minHeight: NotiMetrics.macHitTarget)
            .background(Rectangle().fill(background))
            .overlay(Rectangle().strokeBorder(stroke, lineWidth: hairline))
            .contentShape(Rectangle())
            .onHover { hovering in isHovered = hovering }
            .animation(NotiMotion.press(reduceMotion: reduceMotion), value: isPressed)
            .animation(NotiMotion.press(reduceMotion: reduceMotion), value: isHovered)
            .animation(NotiMotion.state(reduceMotion: reduceMotion), value: isSelected)
    }
}

// MARK: - Sharp Focus Indicator

extension View {
    func notiMacFocusBorder(_ isFocused: Bool, accent: Color = NotiColor.textPrimary) -> some View {
        overlay(
            Rectangle()
                .strokeBorder(isFocused ? accent : Color.clear, lineWidth: 1)
                .allowsHitTesting(false)
        )
    }
}
