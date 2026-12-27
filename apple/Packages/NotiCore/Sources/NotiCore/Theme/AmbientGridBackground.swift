import SwiftUI

/// OLED pure black (`#000000`) surface with a crisp 1 px `24×24 pt` `#141414` technical grid.
/// Non-interactive and hidden from assistive technologies.
public struct AmbientGridBackground: View {
    public let spacing: CGFloat

    @Environment(\.displayScale) private var displayScale

    public init(spacing: CGFloat = NotiMetrics.grid) {
        self.spacing = max(spacing, 1)
    }

    public var body: some View {
        let lineWidth = NotiMetrics.hairline(for: displayScale)
        let halfPixel = lineWidth / 2.0

        Canvas(opaque: true, colorMode: .nonLinear, rendersAsynchronously: false) { context, size in
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(NotiColor.bgPrimary))

            var gridPath = Path()

            var x: CGFloat = spacing
            while x < size.width {
                let alignedX = (x * displayScale).rounded() / displayScale + halfPixel
                gridPath.move(to: CGPoint(x: alignedX, y: 0))
                gridPath.addLine(to: CGPoint(x: alignedX, y: size.height))
                x += spacing
            }

            var y: CGFloat = spacing
            while y < size.height {
                let alignedY = (y * displayScale).rounded() / displayScale + halfPixel
                gridPath.move(to: CGPoint(x: 0, y: alignedY))
                gridPath.addLine(to: CGPoint(x: size.width, y: alignedY))
                y += spacing
            }

            context.stroke(gridPath, with: .color(NotiColor.gridLine), lineWidth: lineWidth)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

#Preview("Ambient Grid Background") {
    ZStack {
        AmbientGridBackground()
            .ignoresSafeArea()
        Text("NOTI GRID 24×24")
            .notiBadgeTextStyle()
            .foregroundStyle(NotiColor.textSecondary)
            .padding(12)
            .notiPanel()
    }
}
