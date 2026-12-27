import SwiftUI

/// Sharp rectangle with an optional 45° top-right chamfer echoing the Noti mark.
public struct ChamferedShape: InsettableShape, Sendable {
    public var chamfer: CGFloat
    private var insetAmount: CGFloat = 0

    public init(chamfer: CGFloat = NotiMetrics.chamfer) {
        self.chamfer = max(chamfer, 0)
    }

    public func inset(by amount: CGFloat) -> ChamferedShape {
        var copy = self
        copy.insetAmount += amount
        return copy
    }

    public func path(in rect: CGRect) -> Path {
        let insetRect = rect.insetBy(dx: insetAmount, dy: insetAmount)
        guard insetRect.width > 0, insetRect.height > 0 else { return Path() }

        // Shift the 45° bevel inward by `insetAmount` perpendicular to the diagonal.
        let adjustedChamfer: CGFloat
        if chamfer > 0 {
            let bevelDelta = insetAmount * (2.0 - sqrt(2.0))
            adjustedChamfer = min(max(chamfer - bevelDelta, 0), min(insetRect.width, insetRect.height))
        } else {
            adjustedChamfer = 0
        }

        var path = Path()
        path.move(to: CGPoint(x: insetRect.minX, y: insetRect.minY))
        path.addLine(to: CGPoint(x: insetRect.maxX - adjustedChamfer, y: insetRect.minY))
        if adjustedChamfer > 0 {
            path.addLine(to: CGPoint(x: insetRect.maxX, y: insetRect.minY + adjustedChamfer))
        }
        path.addLine(to: CGPoint(x: insetRect.maxX, y: insetRect.maxY))
        path.addLine(to: CGPoint(x: insetRect.minX, y: insetRect.maxY))
        path.closeSubpath()
        return path
    }
}

#Preview("Chamfered Shapes") {
    VStack(spacing: 16) {
        ChamferedShape(chamfer: NotiMetrics.chamfer)
            .fill(NotiColor.actionPrimaryBg)
            .frame(width: 220, height: 48)
        ChamferedShape(chamfer: NotiMetrics.chamfer)
            .strokeBorder(NotiColor.borderActive, lineWidth: 1)
            .background(ChamferedShape(chamfer: NotiMetrics.chamfer).fill(NotiColor.bgElevated))
            .frame(width: 220, height: 64)
        ChamferedShape(chamfer: 0)
            .strokeBorder(NotiColor.borderSubtle, lineWidth: 1)
            .frame(width: 220, height: 48)
    }
    .padding(24)
    .background(NotiColor.bgPrimary)
}
