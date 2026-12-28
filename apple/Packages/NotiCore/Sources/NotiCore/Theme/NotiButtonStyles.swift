import SwiftUI

// MARK: - Primary CTA Button Style

/// White mechanical CTA button with optional 6 pt 45° top-right chamfer.
/// Pressed state shifts visibly to `#121212` with white foreground and crisp 1 px border.
public struct NotiPrimaryButtonStyle: ButtonStyle {
    public let chamfer: CGFloat
    public let fullWidth: Bool

    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.displayScale) private var displayScale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(chamfer: CGFloat = NotiMetrics.chamfer, fullWidth: Bool = true) {
        self.chamfer = max(chamfer, 0)
        self.fullWidth = fullWidth
    }

    public func makeBody(configuration: Configuration) -> some View {
        let shape = ChamferedShape(chamfer: chamfer)
        let hairline = NotiMetrics.hairline(for: displayScale)
        let isPressed = configuration.isPressed && isEnabled

        let background: Color = {
            if !isEnabled { return NotiColor.borderSubtle }
            return isPressed ? NotiColor.bgSurfaceActive : NotiColor.actionPrimaryBg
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
            .notiButtonLabelStyle()
            .foregroundStyle(foreground)
            .padding(.horizontal, NotiMetrics.spacingLG)
            .frame(
                minWidth: NotiMetrics.minHitTarget,
                maxWidth: fullWidth ? .infinity : nil,
                minHeight: NotiMetrics.minHitTarget
            )
            .background(shape.fill(background))
            .overlay(shape.strokeBorder(border, lineWidth: hairline))
            .contentShape(shape)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.1), value: isPressed)
    }
}

// MARK: - Outlined Button Style

/// Sharp 1 px bordered secondary button on `#0A0A0A` surface with `#121212` pressed state.
public struct NotiOutlinedButtonStyle: ButtonStyle {
    public let accent: Color
    public let borderColor: Color
    public let chamfer: CGFloat
    public let fullWidth: Bool

    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.displayScale) private var displayScale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(
        accent: Color = NotiColor.textPrimary,
        borderColor: Color = NotiColor.borderSubtle,
        chamfer: CGFloat = 0,
        fullWidth: Bool = false
    ) {
        self.accent = accent
        self.borderColor = borderColor
        self.chamfer = max(chamfer, 0)
        self.fullWidth = fullWidth
    }

    public func makeBody(configuration: Configuration) -> some View {
        let shape = ChamferedShape(chamfer: chamfer)
        let hairline = NotiMetrics.hairline(for: displayScale)
        let isPressed = configuration.isPressed && isEnabled

        let background = isPressed ? NotiColor.bgSurfaceActive : NotiColor.bgElevated
        let foreground = isEnabled ? accent : NotiColor.textMuted
        let stroke = isPressed ? NotiColor.borderActive : (isEnabled ? borderColor : NotiColor.borderSubtle)

        return configuration.label
            .notiButtonLabelStyle()
            .foregroundStyle(foreground)
            .padding(.horizontal, NotiMetrics.spacingMD)
            .frame(
                minWidth: NotiMetrics.minHitTarget,
                maxWidth: fullWidth ? .infinity : nil,
                minHeight: NotiMetrics.minHitTarget
            )
            .background(shape.fill(background))
            .overlay(shape.strokeBorder(stroke, lineWidth: hairline))
            .contentShape(shape)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.1), value: isPressed)
    }
}

// MARK: - Destructive Button Style

/// Discrete 1 px bordered destructive button (`#FF453A`) with `#121212` pressed state.
public struct NotiDestructiveButtonStyle: ButtonStyle {
    public let fullWidth: Bool

    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.displayScale) private var displayScale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(fullWidth: Bool = true) {
        self.fullWidth = fullWidth
    }

    public func makeBody(configuration: Configuration) -> some View {
        let hairline = NotiMetrics.hairline(for: displayScale)
        let isPressed = configuration.isPressed && isEnabled

        let background = isPressed ? NotiColor.bgSurfaceActive : NotiColor.bgElevated
        let foreground = isEnabled ? NotiColor.statusRed : NotiColor.textMuted
        let stroke = isEnabled ? NotiColor.statusRed : NotiColor.borderSubtle

        return configuration.label
            .notiButtonLabelStyle()
            .foregroundStyle(foreground)
            .padding(.horizontal, NotiMetrics.spacingLG)
            .frame(
                minWidth: NotiMetrics.minHitTarget,
                maxWidth: fullWidth ? .infinity : nil,
                minHeight: NotiMetrics.minHitTarget
            )
            .background(Rectangle().fill(background))
            .overlay(Rectangle().strokeBorder(stroke, lineWidth: hairline))
            .contentShape(Rectangle())
            .animation(reduceMotion ? nil : .easeOut(duration: 0.1), value: isPressed)
    }
}

// MARK: - Square Chip Button Style

/// Sharp square toggle chip for Snooze presets (`KI`, `15P`, `1Ó`, `8Ó`, `HOLNAP 08:00`)
/// and 24 h summary filter counters. Guarantees at least a 44×44 pt hit target.
public struct NotiChipButtonStyle: ButtonStyle {
    public let isSelected: Bool
    public let accent: Color

    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.displayScale) private var displayScale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(isSelected: Bool, accent: Color = NotiColor.statusYellow) {
        self.isSelected = isSelected
        self.accent = accent
    }

    public func makeBody(configuration: Configuration) -> some View {
        let hairline = NotiMetrics.hairline(for: displayScale)
        let isPressed = configuration.isPressed && isEnabled

        let background: Color = {
            if isPressed { return NotiColor.bgSurfaceActive }
            return isSelected ? accent.opacity(NotiMetrics.badgeBackgroundOpacity) : NotiColor.bgElevated
        }()

        let foreground: Color = {
            if !isEnabled { return NotiColor.textMuted }
            return isSelected ? accent : NotiColor.textSecondary
        }()

        let stroke: Color = {
            if !isEnabled { return NotiColor.borderSubtle }
            if isSelected { return accent }
            return isPressed ? NotiColor.borderActive : NotiColor.borderSubtle
        }()

        return configuration.label
            .notiBadgeTextStyle()
            .foregroundStyle(foreground)
            .padding(.horizontal, NotiMetrics.spacingMD)
            .padding(.vertical, NotiMetrics.spacingSM)
            .frame(minWidth: NotiMetrics.minHitTarget)
            .background(Rectangle().fill(background))
            .overlay(Rectangle().strokeBorder(stroke, lineWidth: hairline))
            .frame(minHeight: NotiMetrics.minHitTarget)
            .contentShape(Rectangle())
            .animation(reduceMotion ? nil : .easeOut(duration: 0.1), value: isPressed)
    }
}

// MARK: - Static Style Helpers

public extension ButtonStyle where Self == NotiPrimaryButtonStyle {
    static func notiPrimary(
        chamfer: CGFloat = NotiMetrics.chamfer,
        fullWidth: Bool = true
    ) -> NotiPrimaryButtonStyle {
        NotiPrimaryButtonStyle(chamfer: chamfer, fullWidth: fullWidth)
    }
}

public extension ButtonStyle where Self == NotiOutlinedButtonStyle {
    static func notiOutlined(
        accent: Color = NotiColor.textPrimary,
        borderColor: Color = NotiColor.borderSubtle,
        chamfer: CGFloat = 0,
        fullWidth: Bool = false
    ) -> NotiOutlinedButtonStyle {
        NotiOutlinedButtonStyle(
            accent: accent,
            borderColor: borderColor,
            chamfer: chamfer,
            fullWidth: fullWidth
        )
    }
}

public extension ButtonStyle where Self == NotiDestructiveButtonStyle {
    static func notiDestructive(fullWidth: Bool = true) -> NotiDestructiveButtonStyle {
        NotiDestructiveButtonStyle(fullWidth: fullWidth)
    }
}

public extension ButtonStyle where Self == NotiChipButtonStyle {
    static func notiChip(
        isSelected: Bool,
        accent: Color = NotiColor.statusYellow
    ) -> NotiChipButtonStyle {
        NotiChipButtonStyle(isSelected: isSelected, accent: accent)
    }
}

#Preview("Noti Button Styles") {
    VStack(alignment: .leading, spacing: 16) {
        Button("ÚJ CSATORNA") {}
            .buttonStyle(.notiPrimary())

        Button("LÉTREHOZÁS") {}
            .buttonStyle(.notiPrimary(chamfer: 0))

        HStack(spacing: 8) {
            Button("LINK MÁSOLÁSA") {}
                .buttonStyle(.notiOutlined(fullWidth: true))
            Button("TESZT ÉRTESÍTÉS") {}
                .buttonStyle(.notiOutlined(borderColor: NotiColor.borderActive, fullWidth: true))
        }

        HStack(spacing: 8) {
            Button("KI") {}
                .buttonStyle(.notiChip(isSelected: false))
            Button("15P") {}
                .buttonStyle(.notiChip(isSelected: true))
            Button("1Ó") {}
                .buttonStyle(.notiChip(isSelected: false))
        }

        Button("CSATORNA TÖRLÉSE") {}
            .buttonStyle(.notiDestructive())
    }
    .padding(20)
    .background(AmbientGridBackground())
}
