import SwiftUI

/// Exact Noti brand mark vector from SPEC 2.4/B (`viewBox="276 296 472 432"`).
/// Render with `FillStyle(eoFill: true)` (or use `NotiLogoView`).
public struct NotiLogoShape: Shape, Sendable {
    /// Native aspect ratio of the SVG viewBox (`472 / 432`).
    public static let aspectRatio: CGFloat = 472.0 / 432.0

    private static let viewBoxMinX: CGFloat = 276
    private static let viewBoxMinY: CGFloat = 296
    private static let viewBoxWidth: CGFloat = 472
    private static let viewBoxHeight: CGFloat = 432

    public init() {}

    public func path(in rect: CGRect) -> Path {
        guard rect.width > 0, rect.height > 0 else { return Path() }

        let scale = min(rect.width / Self.viewBoxWidth, rect.height / Self.viewBoxHeight)
        let drawnWidth = Self.viewBoxWidth * scale
        let drawnHeight = Self.viewBoxHeight * scale
        let offsetX = rect.minX + (rect.width - drawnWidth) / 2.0
        let offsetY = rect.minY + (rect.height - drawnHeight) / 2.0

        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(
                x: offsetX + (x - Self.viewBoxMinX) * scale,
                y: offsetY + (y - Self.viewBoxMinY) * scale
            )
        }

        var path = Path()

        // Outer silhouette: M276 296 H684 L748 360 V642 H458 L340 728 V642 H276 Z
        path.move(to: pt(276, 296))
        path.addLine(to: pt(684, 296))
        path.addLine(to: pt(748, 360))
        path.addLine(to: pt(748, 642))
        path.addLine(to: pt(458, 642))
        path.addLine(to: pt(340, 728))
        path.addLine(to: pt(340, 642))
        path.addLine(to: pt(276, 642))
        path.closeSubpath()

        // Top message bar: M340 364 H640 V406 H340 Z
        path.move(to: pt(340, 364))
        path.addLine(to: pt(640, 364))
        path.addLine(to: pt(640, 406))
        path.addLine(to: pt(340, 406))
        path.closeSubpath()

        // Middle message bar: M340 448 H640 V490 H340 Z
        path.move(to: pt(340, 448))
        path.addLine(to: pt(640, 448))
        path.addLine(to: pt(640, 490))
        path.addLine(to: pt(340, 490))
        path.closeSubpath()

        // Bottom (shorter) message bar: M340 532 H554 V574 H340 Z
        path.move(to: pt(340, 532))
        path.addLine(to: pt(554, 532))
        path.addLine(to: pt(554, 574))
        path.addLine(to: pt(340, 574))
        path.closeSubpath()

        return path
    }
}

/// Ready-to-render Noti brand mark filled with the even-odd rule.
public struct NotiLogoView: View {
    public let color: Color

    public init(color: Color = NotiColor.textPrimary) {
        self.color = color
    }

    public var body: some View {
        NotiLogoShape()
            .fill(color, style: FillStyle(eoFill: true))
            .aspectRatio(NotiLogoShape.aspectRatio, contentMode: .fit)
            .accessibilityHidden(true)
    }
}

#Preview("Noti Logo") {
    VStack(spacing: 24) {
        NotiLogoView(color: NotiColor.textPrimary)
            .frame(width: 64, height: 58)
        HStack(spacing: 10) {
            NotiLogoView(color: NotiColor.textPrimary)
                .frame(width: 20, height: 18)
            Text("NOTI")
                .notiBrandStyle()
                .foregroundStyle(NotiColor.textPrimary)
        }
    }
    .padding(32)
    .background(NotiColor.bgPrimary)
}
