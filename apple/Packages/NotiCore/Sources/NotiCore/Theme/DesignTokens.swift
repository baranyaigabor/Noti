import SwiftUI

/// Noti design system color tokens (SPEC 2.2), strictly sRGB.
public enum NotiColor: Sendable {
    // MARK: - Backgrounds
    /// `#000000` — Primary OLED pure black background.
    public static let bgPrimary = Color.notiSRGB(0x000000)
    /// `#0A0A0A` — Elevated cards, sheets, and popover background.
    public static let bgElevated = Color.notiSRGB(0x0A0A0A)
    /// `#121212` — Pressed / hover surface state.
    public static let bgSurfaceActive = Color.notiSRGB(0x121212)
    /// `#141414` — 24×24 pt 1 px ambient technical grid lines.
    public static let gridLine = Color.notiSRGB(0x141414)

    // MARK: - Borders
    /// `#222222` — Default 1 px card border and hairline divider.
    public static let borderSubtle = Color.notiSRGB(0x222222)
    /// `#3A3A3A` — Active filter or focused input border.
    public static let borderActive = Color.notiSRGB(0x3A3A3A)

    // MARK: - Typography & Icons
    /// `#FFFFFF` — Primary titles, channel names, and icons.
    public static let textPrimary = Color.notiSRGB(0xFFFFFF)
    /// `#8A8A8A` — Webhook URL preview, timestamps, secondary text.
    public static let textSecondary = Color.notiSRGB(0x8A8A8A)
    /// `#525252` — Placeholders and inactive labels.
    public static let textMuted = Color.notiSRGB(0x525252)

    // MARK: - Actions
    /// `#FFFFFF` — Primary CTA button background.
    public static let actionPrimaryBg = Color.notiSRGB(0xFFFFFF)
    /// `#000000` — Primary CTA button foreground.
    public static let actionPrimaryFg = Color.notiSRGB(0x000000)

    // MARK: - Semantic Status
    /// `#30D158` — OK / Info status (`green`, `ok`, `info`).
    public static let statusGreen = Color.notiSRGB(0x30D158)
    /// `#FFD60A` — Warning status (`yellow`, `warn`) and active Snooze.
    public static let statusYellow = Color.notiSRGB(0xFFD60A)
    /// `#FF453A` — Critical / Error status (`red`, `error`, `critical`) and destructive actions.
    public static let statusRed = Color.notiSRGB(0xFF453A)
    /// `#48484A` — Idle channel (no notifications received yet).
    public static let statusIdle = Color.notiSRGB(0x48484A)

    // MARK: - Semantic Mapping
    public static func status(_ status: ChannelStatus) -> Color {
        switch status {
        case .idle:
            return statusIdle
        case .green:
            return statusGreen
        case .yellow:
            return statusYellow
        case .red:
            return statusRed
        }
    }

    public static func level(_ level: AlertLevel) -> Color {
        switch level {
        case .red:
            return statusRed
        case .yellow:
            return statusYellow
        case .green:
            return statusGreen
        }
    }

    /// 12% tinted badge background for a channel status (SPEC 2.2).
    public static func statusBackground(_ status: ChannelStatus) -> Color {
        self.status(status).opacity(NotiMetrics.badgeBackgroundOpacity)
    }

    /// 12% tinted badge background for an alert level (SPEC 2.2).
    public static func levelBackground(_ level: AlertLevel) -> Color {
        self.level(level).opacity(NotiMetrics.badgeBackgroundOpacity)
    }
}

/// Noti layout, geometry, and spacing metrics.
public enum NotiMetrics: Sendable {
    /// `24 pt` — Ambient background grid pitch.
    public static let grid: CGFloat = 24
    /// `1 pt` — Nominal border width (use `hairline(for:)` for crisp 1 px rendering).
    public static let border: CGFloat = 1
    /// `8 pt` — Status indicator dot size.
    public static let dot: CGFloat = 8
    /// `6 pt` — 45° top-right chamfer leg length on primary CTAs and featured panels.
    public static let chamfer: CGFloat = 6
    /// `0 pt` — Default sharp corner radius.
    public static let cornerRadius: CGFloat = 0
    /// `2 pt` — Maximum permitted corner radius across the entire design system.
    public static let maxCornerRadius: CGFloat = 2
    /// `44 pt` — Minimum interactive hit target dimension (Apple HIG / WCAG).
    public static let minHitTarget: CGFloat = 44
    /// `28 pt` — Minimum pointer-sized interactive target on macOS.
    public static let macHitTarget: CGFloat = 28
    /// `12%` — Status badge background tint opacity (SPEC 2.2).
    public static let badgeBackgroundOpacity: Double = 0.12

    // MARK: - Spacing Scale
    public static let spacingXS: CGFloat = 4
    public static let spacingSM: CGFloat = 8
    public static let spacingMD: CGFloat = 12
    public static let spacingLG: CGFloat = 16
    public static let spacingXL: CGFloat = 24
    public static let screenHorizontalPadding: CGFloat = 16
    public static let cardPadding: CGFloat = 14

    /// Returns an exact 1-physical-pixel stroke width for the given display scale.
    public static func hairline(for displayScale: CGFloat) -> CGFloat {
        1.0 / max(displayScale, 1.0)
    }
}

/// Tracking constants defined in SPEC 2.3.
public enum NotiTracking: Sendable {
    /// `1.8 pt` — App header / brand wordmark (`NOTI`).
    public static let brand: CGFloat = 1.8
    /// `0.6 pt` — Screen and sheet titles.
    public static let title: CGFloat = 0.6
    /// `1.2 pt` — Uppercase CTA button labels.
    public static let button: CGFloat = 1.2
    /// `1.2 pt` — Uppercase section and status badges.
    public static let badge: CGFloat = 1.2
}

private extension Color {
    static func notiSRGB(_ hex: UInt32, opacity: Double = 1.0) -> Color {
        let r = Double((hex >> 16) & 0xFF) / 255.0
        let g = Double((hex >> 8) & 0xFF) / 255.0
        let b = Double(hex & 0xFF) / 255.0
        return Color(.sRGB, red: r, green: g, blue: b, opacity: opacity)
    }
}
