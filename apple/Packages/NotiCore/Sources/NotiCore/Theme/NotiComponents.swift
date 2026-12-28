import SwiftUI

// MARK: - Status Dot

/// Sharp 8×8 pt geometric status indicator dot.
public struct NotiStatusDot: View {
    public let color: Color
    public let size: CGFloat

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(color: Color, size: CGFloat = NotiMetrics.dot) {
        self.color = color
        self.size = size
    }

    public init(status: ChannelStatus, size: CGFloat = NotiMetrics.dot) {
        self.color = NotiColor.status(status)
        self.size = size
    }

    public init(level: AlertLevel, size: CGFloat = NotiMetrics.dot) {
        self.color = NotiColor.level(level)
        self.size = size
    }

    public var body: some View {
        Rectangle()
            .fill(color)
            .frame(width: size, height: size)
            .animation(NotiMotion.state(reduceMotion: reduceMotion), value: color)
            .accessibilityHidden(true)
    }
}

// MARK: - Status Badge

/// Uppercase `JetBrains Mono Medium 11 pt` badge with 12% tinted background and 1 px accent border.
public struct NotiStatusBadge: View {
    public let text: String
    public let accent: Color
    public let showsDot: Bool

    @Environment(\.displayScale) private var displayScale

    public init(_ text: String, accent: Color = NotiColor.textSecondary, showsDot: Bool = false) {
        self.text = text
        self.accent = accent
        self.showsDot = showsDot
    }

    public init(_ text: String, level: AlertLevel, showsDot: Bool = false) {
        self.init(text, accent: NotiColor.level(level), showsDot: showsDot)
    }

    public init(_ text: String, status: ChannelStatus, showsDot: Bool = false) {
        self.init(text, accent: NotiColor.status(status), showsDot: showsDot)
    }

    public var body: some View {
        let hairline = NotiMetrics.hairline(for: displayScale)

        HStack(spacing: NotiMetrics.spacingXS) {
            if showsDot {
                NotiStatusDot(color: accent, size: 6)
            }
            Text(text)
                .notiBadgeTextStyle()
                .foregroundStyle(accent)
                .lineLimit(1)
        }
        .padding(.horizontal, NotiMetrics.spacingSM)
        .padding(.vertical, 3)
        .background(Rectangle().fill(accent.opacity(NotiMetrics.badgeBackgroundOpacity)))
        .overlay(Rectangle().strokeBorder(accent, lineWidth: hairline))
    }
}

// MARK: - Bordered Panel Modifier

/// Applies Noti's `#0A0A0A` elevated surface and crisp 1 px border with optional 45° chamfer.
public struct NotiBorderedPanelModifier: ViewModifier {
    public let background: Color
    public let borderColor: Color
    public let chamfer: CGFloat

    @Environment(\.displayScale) private var displayScale

    public init(
        background: Color = NotiColor.bgElevated,
        borderColor: Color = NotiColor.borderSubtle,
        chamfer: CGFloat = 0
    ) {
        self.background = background
        self.borderColor = borderColor
        self.chamfer = max(chamfer, 0)
    }

    public func body(content: Content) -> some View {
        let shape = ChamferedShape(chamfer: chamfer)
        let hairline = NotiMetrics.hairline(for: displayScale)

        content
            .background(shape.fill(background))
            .overlay(shape.strokeBorder(borderColor, lineWidth: hairline))
    }
}

// MARK: - Hairline Divider

/// Crisp 1-physical-pixel `#222222` horizontal divider.
public struct NotiHairlineDivider: View {
    public let color: Color

    @Environment(\.displayScale) private var displayScale

    public init(color: Color = NotiColor.borderSubtle) {
        self.color = color
    }

    public var body: some View {
        Rectangle()
            .fill(color)
            .frame(height: NotiMetrics.hairline(for: displayScale))
            .accessibilityHidden(true)
    }
}

// MARK: - View Modifiers

public extension View {
    /// Wraps a view in a sharp Noti panel (`#0A0A0A` fill + 1 px border + optional chamfer).
    func notiPanel(
        background: Color = NotiColor.bgElevated,
        borderColor: Color = NotiColor.borderSubtle,
        chamfer: CGFloat = 0
    ) -> some View {
        modifier(
            NotiBorderedPanelModifier(
                background: background,
                borderColor: borderColor,
                chamfer: chamfer
            )
        )
    }

    /// Expands the interactive hit area to at least 44×44 pt without inflating visible chrome.
    func notiMinHitTarget() -> some View {
        self
            .frame(minWidth: NotiMetrics.minHitTarget, minHeight: NotiMetrics.minHitTarget)
            .contentShape(Rectangle())
    }
}

#Preview("Noti Status & Panels") {
    VStack(alignment: .leading, spacing: 16) {
        HStack(spacing: 12) {
            NotiStatusDot(status: .red)
            NotiStatusDot(status: .yellow)
            NotiStatusDot(status: .green)
            NotiStatusDot(status: .idle)
        }

        HStack(spacing: 8) {
            NotiStatusBadge("14:30-IG", accent: NotiColor.statusYellow, showsDot: true)
            NotiStatusBadge("KRITIKUS", level: .red)
            NotiStatusBadge("COPIED", accent: NotiColor.statusGreen)
        }

        VStack(alignment: .leading, spacing: 8) {
            Text("PROD SZERVER")
                .font(.notiHeadline)
                .foregroundStyle(NotiColor.textPrimary)
            NotiHairlineDivider()
            Text("https://noti.example.workers.dev/h/wh_9f8a7b")
                .notiMonoStyle()
                .foregroundStyle(NotiColor.textSecondary)
        }
        .padding(NotiMetrics.cardPadding)
        .notiPanel(chamfer: NotiMetrics.chamfer)
    }
    .padding(20)
    .background(AmbientGridBackground())
}
